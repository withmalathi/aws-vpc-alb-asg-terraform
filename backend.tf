terraform {
  backend "s3" {
    bucket       = "vpc-alb-asg-tfstate-1795857797-26538"
    key          = "aws-vpc-alb-asg-terraform/terraform.tfstate"
    region       = "us-west-2"
    encrypt      = true
    use_lockfile = true
  }
}
