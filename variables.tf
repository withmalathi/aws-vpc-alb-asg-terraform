variable "aws_region" {
  description = "AWS region for this deployment."
  type        = string
  default     = "us-west-2"
}

variable "availability_zones" {
  description = "Two AWS Availability Zones for the deployment."
  type        = list(string)
  default     = ["us-west-2a", "us-west-2b"]

  validation {
    condition     = length(var.availability_zones) == 2
    error_message = "Provide exactly two Availability Zones."
  }
}

variable "project_name" {
  description = "Short project name used in resource names and tags."
  type        = string
  default     = "vpc-alb-asg-lab"
}

variable "environment" {
  description = "Environment tag."
  type        = string
  default     = "dev"
}

variable "vpc_cidr" {
  description = "CIDR block for the VPC."
  type        = string
  default     = "10.0.0.0/16"
}

variable "public_subnet_cidrs" {
  description = "Two public subnet CIDR blocks, one per Availability Zone."
  type        = list(string)
  default     = ["10.0.1.0/24", "10.0.2.0/24"]

  validation {
    condition     = length(var.public_subnet_cidrs) == 2
    error_message = "Provide exactly two public subnet CIDR blocks."
  }
}

variable "private_subnet_cidrs" {
  description = "Two private subnet CIDR blocks, one per Availability Zone."
  type        = list(string)
  default     = ["10.0.11.0/24", "10.0.12.0/24"]

  validation {
    condition     = length(var.private_subnet_cidrs) == 2
    error_message = "Provide exactly two private subnet CIDR blocks."
  }
}

variable "allowed_ssh_cidr" {
  description = "Your public IP in CIDR notation, for example 203.0.113.10/32. Never use 0.0.0.0/0."
  type        = string

  validation {
    condition = (
      can(cidrhost(var.allowed_ssh_cidr, 0)) &&
      can(regex("/32$", var.allowed_ssh_cidr))
    )
    error_message = "allowed_ssh_cidr must be a valid /32 CIDR for your public IP."
  }
}

variable "key_pair_name" {
  description = "Existing EC2 key pair name in the selected AWS region."
  type        = string
}

variable "bastion_instance_type" {
  description = "EC2 instance type for the bastion host."
  type        = string
  default     = "t3.micro"
}

variable "app_instance_type" {
  description = "EC2 instance type for application instances."
  type        = string
  default     = "t3.micro"
}

variable "asg_min_size" {
  type        = number
  description = "Minimum number of application instances."
  default     = 2
}

variable "asg_desired_capacity" {
  type        = number
  description = "Initial desired number of application instances."
  default     = 2
}

variable "asg_max_size" {
  type        = number
  description = "Maximum number of application instances."
  default     = 4
}

variable "cpu_target_value" {
  type        = number
  description = "Target average CPU utilization for target tracking."
  default     = 50
}

variable "root_volume_size" {
  type        = number
  description = "Root EBS volume size in GiB for EC2 instances."
  default     = 8
}
