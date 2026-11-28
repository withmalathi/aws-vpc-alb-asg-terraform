terraform {
  backend "s3" {
    bucket       = "REPLACE_WITH_YOUR_S3_STATE_BUCKET"
    key          = "aws-vpc-alb-asg-terraform/terraform.tfstate"
    region       = "us-west-2"
    encrypt      = true
    use_lockfile = true
  }
}
