terraform {
  backend "s3" {
    bucket       = "vpc-alb-asg-tfstate-430986758686-1796119093"
    key          = "aws-vpc-alb-asg-terraform/terraform.tfstate"
    region       = "us-west-2"
    encrypt      = true
    use_lockfile = true
  }
}
