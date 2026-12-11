# Oracle Cloud foundation, built to fit the Always Free tier.
#
#   1. Offsite backups   Object Storage bucket with a 30 day retention lock.
#                        AWS writes to it through a WRITE ONLY pre-authenticated request.
#   2. Outside-in view   a small Arm VM running Prometheus, blackbox exporter and Grafana
#                        (configured by Ansible). It probes the AWS API from a different
#                        cloud, so it still alerts if AWS itself is the thing that is down.
#   3. Image mirror      a private OCI Container Registry repository. Every image pushed
#                        to Amazon ECR is also pushed here, so the app is not locked to AWS.
#
# Auth: the OCI provider reads your API key from ~/.oci/config (oci setup config).
# Apply from your laptop; this stack changes rarely and is not in the deploy pipeline.

terraform {
  required_version = ">= 1.11"

  required_providers {
    oci = {
      source  = "oracle/oci"
      version = "~> 7.0"
    }
  }

  backend "s3" {}
}

provider "oci" {
  region              = var.region
  config_file_profile = var.oci_profile
}

data "oci_objectstorage_namespace" "this" {
  compartment_id = var.tenancy_ocid
}

data "oci_identity_availability_domains" "ads" {
  compartment_id = var.tenancy_ocid
}

# Everything for this project lives in its own compartment: easy to find, scope and delete.
resource "oci_identity_compartment" "triage" {
  compartment_id = var.tenancy_ocid
  name           = var.name
  description    = "Hotel guest triage: offsite backups and external monitoring"
  enable_delete  = true
}

# ---------------------------------------------------------------- offsite backups

resource "oci_objectstorage_bucket" "backups" {
  compartment_id = oci_identity_compartment.triage.id
  namespace      = data.oci_objectstorage_namespace.this.namespace
  name           = "${var.name}-ticket-backups"
  access_type    = "NoPublicAccess"
  storage_tier   = "Standard"

  # Retention rules cannot be combined with versioning. The rule is stronger anyway:
  # no object can be changed or deleted for 30 days, by anyone.
  versioning = "Disabled"

  retention_rules {
    display_name = "keep-30-days"
    duration {
      time_amount = 30
      time_unit   = "DAYS"
    }
  }
}

# The only door AWS gets: create new objects. It cannot list, read, overwrite or delete.
resource "oci_objectstorage_preauthrequest" "backup_writer" {
  namespace    = data.oci_objectstorage_namespace.this.namespace
  bucket       = oci_objectstorage_bucket.backups.name
  name         = "aws-backup-writer"
  access_type  = "AnyObjectWrite"
  time_expires = var.backup_par_expires # rotate before this date: create a new one, update the AWS secret
}

# ---------------------------------------------------------------- image mirror

# Repository names in OCIR are unique per tenancy namespace, not per compartment.
resource "oci_artifacts_container_repository" "app" {
  compartment_id = oci_identity_compartment.triage.id
  display_name   = "${var.name}-app"
  is_public      = false
  is_immutable   = true # same rule as ECR: a tag can never point to different code
}

# ---------------------------------------------------------------- network for the monitoring VM

resource "oci_core_vcn" "main" {
  compartment_id = oci_identity_compartment.triage.id
  cidr_blocks    = ["10.40.0.0/16"]
  display_name   = "${var.name}-vcn"
  dns_label      = "triage"
}

resource "oci_core_internet_gateway" "main" {
  compartment_id = oci_identity_compartment.triage.id
  vcn_id         = oci_core_vcn.main.id
  display_name   = "${var.name}-igw"
}

resource "oci_core_route_table" "public" {
  compartment_id = oci_identity_compartment.triage.id
  vcn_id         = oci_core_vcn.main.id
  display_name   = "${var.name}-public"

  route_rules {
    destination       = "0.0.0.0/0"
    network_entity_id = oci_core_internet_gateway.main.id
  }
}

# Only YOUR IP can reach SSH and Grafana. Everything outbound is allowed (it needs to probe AWS).
resource "oci_core_security_list" "monitor" {
  compartment_id = oci_identity_compartment.triage.id
  vcn_id         = oci_core_vcn.main.id
  display_name   = "${var.name}-monitor"

  egress_security_rules {
    destination = "0.0.0.0/0"
    protocol    = "all"
  }

  ingress_security_rules {
    source   = var.admin_cidr
    protocol = "6" # TCP
    tcp_options {
      min = 22
      max = 22
    }
  }

  ingress_security_rules {
    source   = var.admin_cidr
    protocol = "6"
    tcp_options {
      min = 3000
      max = 3000
    }
  }
}

resource "oci_core_subnet" "public" {
  compartment_id    = oci_identity_compartment.triage.id
  vcn_id            = oci_core_vcn.main.id
  cidr_block        = "10.40.1.0/24"
  display_name      = "${var.name}-public"
  dns_label         = "public"
  route_table_id    = oci_core_route_table.public.id
  security_list_ids = [oci_core_security_list.monitor.id]
}

# ---------------------------------------------------------------- monitoring VM

data "oci_core_images" "ubuntu_arm" {
  compartment_id           = var.tenancy_ocid
  operating_system         = "Canonical Ubuntu"
  operating_system_version = "24.04"
  shape                    = var.instance_shape
  sort_by                  = "TIMECREATED"
  sort_order               = "DESC"
}

resource "oci_core_instance" "monitor" {
  compartment_id      = oci_identity_compartment.triage.id
  availability_domain = data.oci_identity_availability_domains.ads.availability_domains[var.availability_domain_index].name
  display_name        = "${var.name}-monitor"
  shape               = var.instance_shape

  # Sized inside the Always Free Arm allowance. Oracle reduced that allowance in 2026,
  # so check the current limits before you raise these numbers.
  dynamic "shape_config" {
    for_each = var.instance_shape == "VM.Standard.A1.Flex" ? [1] : []
    content {
      ocpus         = var.instance_ocpus
      memory_in_gbs = var.instance_memory_gb
    }
  }

  create_vnic_details {
    subnet_id        = oci_core_subnet.public.id
    assign_public_ip = true
  }

  source_details {
    source_type             = "image"
    source_id               = data.oci_core_images.ubuntu_arm.images[0].id
    boot_volume_size_in_gbs = 50
  }

  metadata = {
    ssh_authorized_keys = var.ssh_public_key
  }

  # Only the v2 metadata endpoint, which requires a header: blocks a class of SSRF attacks.
  instance_options {
    are_legacy_imds_endpoints_disabled = true
  }
}
