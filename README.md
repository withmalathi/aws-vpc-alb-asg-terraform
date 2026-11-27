# AWS VPC + Application Load Balancer + Auto Scaling with Terraform

A learning project that provisions a two-AZ AWS network, public Application Load Balancer, private EC2 Auto Scaling Group, bastion host, NAT Gateway, CloudWatch dashboard, and S3 remote Terraform state.

## Architecture

- One VPC across two Availability Zones
- Two public subnets: ALB and bastion
- Two private subnets: Auto Scaling application instances
- Internet Gateway for public subnet internet access
- One NAT Gateway shared by both private subnets to reduce lab cost
- Application Load Balancer forwarding HTTP traffic to NGINX instances
- Launch Template and Auto Scaling Group with CPU target tracking
- IAM instance profile with Systems Manager permissions
- S3 remote state with native S3 lockfile

> Cost and availability note: this is a demonstration design, not a production-ready highly available architecture. A single NAT Gateway is a cost-saving choice and is a single-AZ dependency. The ALB and ASG span two AZs. NAT Gateway, ALB, EC2, EBS, public IPv4 and data transfer charges may apply.

## Prerequisites

- AWS account with permission to create the resources in this project
- Terraform 1.10 or later
- AWS CLI v2
- An EC2 key pair created in the selected region
- Your current public IP in CIDR notation for bastion SSH
- S3 bucket created in the same region for Terraform state

Use an IAM identity or role with least-privilege permissions. Do not use root access keys. Configure the AWS CLI with an IAM Identity Center profile or another approved credential method.

## 1. Create the remote state bucket first

The S3 bucket must exist before `terraform init`, because Terraform must access the backend before it can plan or create resources.

Create a globally unique bucket in `us-east-1`. Enable versioning and block all public access. Example:

```bash
aws s3api create-bucket \
  --bucket YOUR_UNIQUE_STATE_BUCKET_NAME \
  --region us-east-1

aws s3api put-bucket-versioning \
  --bucket YOUR_UNIQUE_STATE_BUCKET_NAME \
  --versioning-configuration Status=Enabled

aws s3api put-public-access-block \
  --bucket YOUR_UNIQUE_STATE_BUCKET_NAME \
  --public-access-block-configuration \
  BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
```

For `us-east-1`, do not add `--create-bucket-configuration LocationConstraint=...`.

For stronger protection, enable default bucket encryption and restrict bucket access to the Terraform operator role. The backend bucket is a separate prerequisite and is not deleted by this project's `terraform destroy`.

Edit `backend.tf` and replace `REPLACE_WITH_YOUR_TERRAFORM_STATE_BUCKET` with your bucket name.

This project uses native S3 lockfiles (`use_lockfile = true`), which requires Terraform 1.10 or later. A DynamoDB lock table is not required for this configuration.

## 2. Configure AWS CLI and project variables

```bash
aws configure --profile devops-lab
export AWS_PROFILE=devops-lab
aws sts get-caller-identity
```

If you use IAM Identity Center, sign in with:

```bash
aws sso login --profile devops-lab
export AWS_PROFILE=devops-lab
aws sts get-caller-identity
```

Copy the example variables file:

```bash
cp terraform.tfvars.example terraform.tfvars
```

Edit `terraform.tfvars`:
- Set `allowed_ssh_cidr` to your current public IP with `/32`.
- Set `key_pair_name` to an EC2 key pair that exists in `us-east-1`.
- Adjust instance sizes and scaling limits if needed.

Do not commit `terraform.tfvars`, private keys, or credentials.

## 3. Initialize, format, validate and plan

```bash
terraform init
terraform fmt -recursive
terraform validate
terraform plan -out=tfplan
```

Review the plan and estimated costs before applying.

## 4. Apply

```bash
terraform apply tfplan
```

Retrieve outputs:

```bash
terraform output
terraform output -raw alb_url
terraform output -raw bastion_public_ip
```

The first launch may take several minutes while the NAT Gateway, load balancer, EC2 instances, and NGINX user-data scripts become ready.

## 5. Verify the load balancer

Open the URL returned by:

```bash
terraform output -raw alb_url
```

Refresh several times. The page displays the hostname of the instance that served the request. Target health can be checked in the EC2 console under Target Groups, or with:

```bash
aws elbv2 describe-target-health \
  --target-group-arn "$(terraform output -raw target_group_arn)" \
  --region us-east-1
```

If you want to use this command, add the following output to `outputs.tf`:

```hcl
output "target_group_arn" {
  value = aws_lb_target_group.app.arn
}
```

## 6. Verify Auto Scaling

The Auto Scaling Group starts with two instances. Target tracking aims to maintain average ASG CPU utilization near the configured target. Scaling is not instantaneous; CloudWatch metrics, evaluation periods, instance launch, and health checks take time.

Use the bastion to SSH to private instances. A convenient secure option is SSH agent forwarding from your workstation, rather than copying the private key to the bastion.

Example from a workstation with the key loaded into `ssh-agent`:

```bash
ssh-add /path/to/your-key.pem
ssh -A -i /path/to/your-key.pem ubuntu@BASTION_PUBLIC_IP
```

From the bastion, connect to a private instance using its private IP and the forwarded agent:

```bash
ssh ubuntu@PRIVATE_INSTANCE_IP
```

The EC2 key pair must match the key used by the instances. Do not copy your private key onto the bastion.

Install and run CPU load on a private application instance:

```bash
sudo apt-get update
sudo apt-get install -y stress-ng
stress-ng --cpu 2 --timeout 10m
```

Monitor:
- EC2 CPU utilization
- CloudWatch dashboard
- EC2 Auto Scaling Group desired, current and maximum capacity
- Activity history
- Target group health

Stop the stress test and wait for CPU utilization to fall. Target tracking may scale in after its evaluation and cooldown period. Do not expect an immediate scale-in.

## 7. Clean up

Destroy the infrastructure after the lab:

```bash
terraform destroy
```

Confirm in the AWS Console that the project resources have been removed. Check the Billing console and Cost Explorer separately for any remaining or accrued charges.

The S3 remote state bucket is intentionally retained. Delete it only after you are certain the state is no longer needed and you have handled any required state backup.

## Troubleshooting notes

- **Backend init fails:** confirm the bucket exists, the bucket region matches `backend.tf`, and the IAM identity can access the bucket and lockfile.
- **No SSH access:** confirm your public IP is current, the key pair is correct, and inbound TCP/22 is restricted to your IP.
- **ALB target unhealthy:** confirm the app security group permits TCP/80 from the ALB security group and NGINX user data completed.
- **Instances cannot install packages:** confirm the private route table points to the NAT Gateway and the NAT Gateway is in a public subnet with an Elastic IP and route to the Internet Gateway.
- **No scale-out:** CPU must remain elevated long enough for CloudWatch and target tracking to react. Check ASG activity history and scaling limits.

## Important design limitations

- One NAT Gateway is shared by both private subnets to reduce cost. It is not a multi-AZ NAT design.
- HTTP is used for this learning lab. A production deployment should use HTTPS with an ACM certificate and an appropriate DNS name.
- SSH access is demonstrated with a bastion and a tightly restricted source CIDR. For production, prefer Systems Manager Session Manager and consider removing inbound SSH entirely.
- This project creates resources that incur charges. Destroy them after the demonstration.

## Learning outcomes

- Build AWS networking with Terraform
- Understand public and private subnets and routing
- Deploy an internet-facing Application Load Balancer
- Run private application instances in an Auto Scaling Group
- Understand CPU target tracking and CloudWatch metrics
- Manage Terraform state remotely with S3 locking
- Verify infrastructure and clean it up responsibly
