# prod: the production pattern. Costs more per hour, so bring it up for demos
# and load tests, then destroy it. The code is identical to dev.
environment = "prod"
vpc_cidr    = "10.30.0.0/16"

enable_nat_gateway = true # tasks in private subnets, no public IPs
enable_waf         = true # rate limiting and AWS managed rules in front of the ALB
# certificate_arn  = "arn:aws:acm:us-east-1:123456789012:certificate/..."  # set this for HTTPS

api_min_tasks     = 2 # one per Availability Zone: survives an AZ failure
api_max_tasks     = 4
worker_min_tasks  = 2
worker_max_tasks  = 6
bake_time_minutes = 5 # old version stays ready for 5 minutes after the switch

enable_offsite_backup = false # set true after you store the Oracle URL in the secret

create_budget = false
