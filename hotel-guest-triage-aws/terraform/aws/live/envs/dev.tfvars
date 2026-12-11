# dev: cheap, fast feedback, easy to break and rebuild.
environment = "dev"
vpc_cidr    = "10.20.0.0/16"

enable_nat_gateway = false # tasks in public subnets, locked down by security groups
enable_waf         = false # off so a load test from one laptop is not blocked

api_min_tasks     = 1
api_max_tasks     = 2
worker_min_tasks  = 1
worker_max_tasks  = 2 # deliberately low: your load test should find this bottleneck
bake_time_minutes = 1

enable_offsite_backup = false # set true after you store the Oracle URL in the secret

create_budget      = true # the budget is account wide, so only one environment creates it
monthly_budget_usd = 50

# staff_email and alarm_email: pass with -var, a local *.auto.tfvars file (git ignored),
# or TF_VAR_staff_email / TF_VAR_alarm_email. In CI they come from GitHub variables.
