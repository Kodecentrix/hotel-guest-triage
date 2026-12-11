# One registry for all environments.
# The pipeline builds the image ONCE, tags it with the git commit SHA, and promotes
# that exact image from dev to prod. Prod never runs something dev did not test.

resource "aws_ecr_repository" "app" {
  name = "${var.project}-app"

  # IMMUTABLE: a tag like "3f9c2a1" can never be overwritten with different code.
  image_tag_mutability = "IMMUTABLE"

  image_scanning_configuration {
    scan_on_push = true # the deploy pipeline blocks images with CRITICAL findings
  }

  encryption_configuration {
    encryption_type = "KMS"
  }
}

# Keep storage (and cost) under control.
resource "aws_ecr_lifecycle_policy" "app" {
  repository = aws_ecr_repository.app.name

  policy = jsonencode({
    rules = [
      {
        rulePriority = 1
        description  = "Remove untagged images after 7 days"
        selection = {
          tagStatus   = "untagged"
          countType   = "sinceImagePushed"
          countUnit   = "days"
          countNumber = 7
        }
        action = { type = "expire" }
      },
      {
        rulePriority = 2
        description  = "Keep the 30 most recent images"
        selection = {
          tagStatus   = "any"
          countType   = "imageCountMoreThan"
          countNumber = 30
        }
        action = { type = "expire" }
      },
    ]
  })
}
