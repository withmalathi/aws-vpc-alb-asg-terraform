terraform {
  backend "s3" {
    # Create this bucket before running terraform init.
    # Replace the value below with your globally unique S3 bucket name.
    bucket       = "REPLACE_WITH_YOUR_TERRAFORM_STATE_BUCKET"
    key          = "aws-vpc-alb-asg-terraform/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }
}
