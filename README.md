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


# AWS VPC, Application Load Balancer & Auto Scaling Using Terraform

## 1. Project Overview

### Project Title
**From Zero to Hero: AWS VPC, Load Balancer & Auto Scaling Using Terraform**

### Project Objective

In this hands-on project, we will build an AWS infrastructure using Terraform.

We will create a custom VPC across two Availability Zones, configure public and private subnets, deploy an Application Load Balancer, and use an Auto Scaling Group to manage EC2 instances.

We will also configure monitoring using Amazon CloudWatch and use an S3 bucket as the Terraform remote state backend.

The project will be implemented step by step, with verification at every stage.

### Planned Architecture

The following components are planned:

- Custom AWS VPC
- Two public subnets across two Availability Zones
- Two private subnets across two Availability Zones
- Internet Gateway
- NAT Gateway
- Public route tables
- Private route tables
- Bastion host
- Application Load Balancer
- Target Group
- EC2 Launch Template
- Auto Scaling Group
- Target Tracking Scaling Policy
- IAM Role and Instance Profile
- CloudWatch Dashboard
- S3 Remote Terraform State with state locking

**Architecture design decision:** For this learning lab, we plan to use one NAT Gateway shared by both private subnets to reduce costs. This is not a highly available, multi-AZ NAT Gateway design.

---

## 2. Project Environment

### Local Environment

| Component | Configuration |
|---|---|
| Operating System | Ubuntu 24.04 LTS |
| Environment | WSL2 |
| Terminal | Ubuntu |
| Project directory | `~/projects/aws-vpc-alb-asg-terraform` |
| AWS CLI | 2.35.3 (version observed) |
| Terraform | 1.15.7 (version observed; recheck before initialization) |

### AWS Configuration

| Component | Configuration |
|---|---|
| Cloud Provider | Amazon Web Services |
| Region | US West (Oregon) |
| Region Code | `us-west-2` |
| IAM User | `vpc-alb-asg-lab-user` |
| AWS CLI Profile | `vpc-alb-asg-lab` |
| Authentication | IAM user programmatic credentials |

**Important:** AWS account and identity values are not included in this README. Credentials must never be committed to GitHub.

---

## 3. Phase 1 – Local Environment Preparation

### Step 1.1 – Open WSL Ubuntu

Open the Ubuntu terminal in WSL.

### Step 1.2 – Create the project directory

```bash
mkdir -p ~/projects
cd ~/projects
```

Navigate to the project directory:

```bash
cd ~/projects/aws-vpc-alb-asg-terraform
```

Verify the current directory:

```bash
pwd
```

Expected output:

```text
/home/malathi/projects/aws-vpc-alb-asg-terraform
```

### Step 1.3 – Update Ubuntu package information

Run:

```bash
sudo apt update
```

This refreshes the local package indexes so Ubuntu can identify available package updates.

During the initial update, a HashiCorp repository signing-key warning appeared:

```text
NO_PUBKEY FC9CA96ACA026560
```

This indicated that the HashiCorp repository signing key was missing. The repository configuration needs to be corrected before relying on it for Terraform updates.

### Step 1.4 – Check AWS CLI installation

Run:

```bash
aws --version
```

Version observed:

```text
aws-cli/2.35.3 Python/3.14.5 Linux/6.6.114.1-microsoft-standard-WSL2 exe/x86_64.ubuntu.24
```

### Step 1.5 – Check Terraform installation

Run:

```bash
terraform version
```

Version observed:

```text
Terraform v1.15.7
on linux_amd64
```

Terraform displayed an update notification for version 1.17.2.

**Note:** Recheck the installed Terraform version before starting the deployment. Do not assume that the upgrade has completed until verified.

---

## 4. Phase 2 – Create a Dedicated IAM User

### Why do we need a separate IAM user?

We are using a dedicated IAM user for this project to separate its credentials and permissions from those used in our earlier AWS EC2 and NGINX project.

This provides a separate identity for the lab. It does not, by itself, prevent credential theft. We must also follow least-privilege access and credential-protection practices.

### Step 2.1 – Create the IAM user

Navigate to:

AWS Management Console → IAM → Users → Create user

User name:

```text
vpc-alb-asg-lab-user
```

Console access:

```text
Disabled
```

We only need programmatic access through the AWS CLI for this project.

### Step 2.2 – Create an IAM permissions group

Choose:

```text
Add user to group
```

Create a new group:

```text
VPC-ALB-ASG-Terraform-Lab
```

The new IAM user is associated with this group.

### Step 2.3 – Configure the access key

Navigate to:

IAM → Users → vpc-alb-asg-lab-user → Security credentials → Access keys

Choose the appropriate programmatic access option.

Access key description:

```text
Terraform VPC ALB ASG learning lab - WSL Ubuntu CLI
```

Create the access key and securely save the credentials.

**Security precautions:**

- Never upload access keys to GitHub.
- Never include credentials in README files.
- Never share the secret access key in screenshots or recordings.
- Do not store credentials in Terraform configuration files.
- Use temporary credentials or IAM Identity Center where practical.
- Rotate or deactivate exposed access keys.

### Step 2.4 – IAM permissions

The dedicated group is:

```text
VPC-ALB-ASG-Terraform-Lab
```

The group permissions must be checked and confirmed before Terraform deployment.

The project will require access to services such as:

- Amazon VPC
- Amazon EC2
- Elastic Load Balancing
- Auto Scaling
- Amazon CloudWatch
- Amazon S3
- AWS IAM

IAM role creation, instance profile management and `iam:PassRole` permissions are particularly important.

**Status:** The IAM user and group were created, and programmatic authentication was verified. Final permission coverage still needs to be reviewed.

---

## 5. Phase 3 – Configure AWS CLI

### Step 3.1 – Identify existing AWS CLI profiles

Run:

```bash
aws configure list-profiles
```

Initially, the following profiles were present:

```text
default
ec2-nginx-lab
```

We decided to use a separate profile for this project.

### Step 3.2 – Configure the new AWS CLI profile

Run:

```bash
aws configure --profile vpc-alb-asg-lab
```

Enter the newly created IAM user's access key and secret access key locally.

Configuration:

```text
AWS Access Key ID: Enter your new access key
AWS Secret Access Key: Enter your new secret access key
Default region name: us-west-2
Default output format: json
```

Never include the actual access key or secret key in this README.

### Step 3.3 – Set the active AWS profile

Run:

```bash
export AWS_PROFILE=vpc-alb-asg-lab
```

### Step 3.4 – Set the AWS region

Run:

```bash
export AWS_DEFAULT_REGION=us-west-2
```

### Step 3.5 – Verify the environment variables

Run:

```bash
echo "$AWS_PROFILE"
```

Expected output:

```text
vpc-alb-asg-lab
```

Run:

```bash
echo "$AWS_DEFAULT_REGION"
```

Expected output:

```text
us-west-2
```

### Step 3.6 – Verify AWS authentication

Run:

```bash
aws sts get-caller-identity
```

Successful response structure:

```json
{
    "UserId": "<masked-user-id>",
    "Account": "<masked-account-id>",
    "Arn": "arn:aws:iam::<masked-account-id>:user/vpc-alb-asg-lab-user"
}
```

This confirms that AWS recognizes the new IAM identity and that the CLI credentials are working.

### Step 3.7 – Verify configured profiles

Run:

```bash
aws configure list-profiles
```

The active project profile should appear:

```text
default
vpc-alb-asg-lab
```

The old `ec2-nginx-lab` profile was removed from the local AWS CLI configuration.

**Important:** Removing a local AWS CLI profile and deleting an IAM user in AWS are separate operations. Removing a profile does not delete an IAM user or deactivate its access keys.

---

## 6. Phase 4 – Verify AWS Region

### Why did we choose Oregon?

We decided to use US West (Oregon) consistently throughout this project.

AWS Region:

```text
us-west-2
```

Region name:

```text
US West (Oregon)
```

All AWS resources, including the S3 backend bucket, will use this region unless a service has a specific global or regional configuration requirement.

### Step 4.1 – Configure the AWS CLI region

Run:

```bash
aws configure set region us-west-2 --profile vpc-alb-asg-lab
```

Set the environment variables again:

```bash
export AWS_PROFILE=vpc-alb-asg-lab
export AWS_DEFAULT_REGION=us-west-2
```

### Step 4.2 – Verify the configured region

Run:

```bash
aws configure get region --profile vpc-alb-asg-lab
```

Expected output:

```text
us-west-2
```

### Step 4.3 – Verify the active AWS configuration

Run:

```bash
aws configure list
```

Also verify:

```bash
aws sts get-caller-identity
```

The active profile should authenticate as:

```text
vpc-alb-asg-lab-user
```

The active region should be:

```text
us-west-2
```

**Note:** The `export` commands apply to the current terminal session. When opening a new terminal, set the variables again or configure a project-specific environment-loading method.

---

## 7. Phase 5 – Verify Available Availability Zones

### Why do we need multiple Availability Zones?

An Availability Zone is an isolated location within an AWS Region.

Using multiple Availability Zones helps distribute infrastructure and reduces dependency on a single Availability Zone.

For our project, we plan to deploy the application infrastructure across two Availability Zones.

### Step 5.1 – List available Availability Zones

Run:

```bash
aws ec2 describe-availability-zones \
  --region "$AWS_DEFAULT_REGION" \
  --query "AvailabilityZones[?State=='available'].ZoneName" \
  --output table
```

### Step 5.2 – Verified output

The command returned:

```text
---------------------------
|DescribeAvailabilityZones|
+-------------------------+
|  us-west-2a             |
|  us-west-2b             |
|  us-west-2c             |
|  us-west-2d             |
+-------------------------+
```

We confirmed that four Availability Zones were returned in the Oregon Region.

For this project, we will select two Availability Zones and make their configuration reusable through Terraform variables.

**Note:** Availability Zone names can be mapped differently between AWS accounts. We will use the actual values returned for our account rather than assuming the same physical zone mapping across accounts.

---

## 8. Current Project Status

| Phase | Activity | Status |
|---|---|---|
| 1 | Local environment preparation | In progress / versions to recheck |
| 2 | Dedicated IAM user creation | Completed |
| 3 | AWS CLI profile configuration | Completed |
| 4 | Oregon region configuration | Completed |
| 5 | Availability Zone verification | Completed |
| 6 | IAM permissions review | Pending |
| 7 | S3 remote state bucket | Pending |
| 8 | Terraform backend configuration | Pending |
| 9 | Terraform variables and provider configuration | Pending |
| 10 | VPC and networking | Pending |
| 11 | Security groups and IAM roles | Pending |
| 12 | Bastion host | Pending |
| 13 | Application Load Balancer | Pending |
| 14 | Launch Template and Auto Scaling | Pending |
| 15 | CloudWatch monitoring | Pending |
| 16 | Application testing and scaling demonstration | Pending |
| 17 | Infrastructure cleanup | Pending |

---

## 9. Important Project Configuration Decisions

We will maintain the following configuration consistently:

| Configuration | Value |
|---|---|
| AWS Region | `us-west-2` |
| AWS CLI Profile | `vpc-alb-asg-lab` |
| IAM User | `vpc-alb-asg-lab-user` |
| VPC CIDR | `10.0.0.0/16` |
| Public Subnet 1 | `10.0.1.0/24` |
| Public Subnet 2 | `10.0.2.0/24` |
| Private Subnet 1 | `10.0.11.0/24` |
| Private Subnet 2 | `10.0.12.0/24` |
| Availability Zones | Two selected from the verified Oregon AZ list |

We will define reusable values in Terraform variables wherever possible.

The S3 backend configuration is an exception: Terraform initializes the backend before evaluating normal Terraform input variables, so its bucket name and region must be configured directly in the backend configuration or supplied through backend configuration.

---

## 10. Next Steps

Before creating AWS infrastructure, we will:

1. Recheck Terraform and AWS CLI versions.
2. Review the IAM group's attached policies and permissions.
3. Select two Availability Zones using Terraform variables.
4. Create an S3 bucket in `us-west-2`.
5. Enable S3 versioning, encryption and public access blocking.
6. Configure Terraform's S3 remote backend with native state locking.
7. Configure `variables.tf`, `provider.tf` and `terraform.tfvars`.
8. Run `terraform fmt`, `terraform init` and `terraform validate`.
9. Review the Terraform plan before applying any infrastructure.

**Cost reminder:** NAT Gateway, ALB, EC2 instances, EBS volumes, public IPv4 addresses and data transfer can incur AWS charges. We will monitor resources and clean up the lab after testing. The remote state bucket will be retained unless we explicitly decide to remove it.

---

**Project documentation rule:** Each phase will be added to this README only after its commands have been executed and its results verified. Screenshots and actual outputs will be included as we progress.


## 6. Phase 6 – Security and IAM Permissions Review

### Step 6.1 – Protect AWS credentials

AWS CLI credentials are stored locally and are not part of the project repository.

Credential location:

```text
~/.aws/credentials
```

Security practices followed:

- Do not display credentials during video recording.
- Do not commit access keys or secret keys to GitHub.
- Do not include credentials in Terraform files.
- Keep private keys and credential CSV files outside the repository.
- Use a dedicated AWS CLI profile for this project.

### Step 6.2 – Review IAM permissions

IAM user:

```text
vpc-alb-asg-lab-user
```

Permissions group:

```text
VPC-ALB-ASG-Terraform-Lab
```

Policies currently attached:

1. AmazonEC2FullAccess
2. AmazonS3FullAccess
3. AmazonVPCFullAccess
4. AutoScalingFullAccess
5. CloudWatchFullAccess
6. ElasticLoadBalancingFullAccess
7. IAMFullAccess

These permissions cover the main AWS services required by our Terraform lab.

**Security note:** These AWS-managed policies grant broad permissions. They are temporary learning-lab permissions, not a recommended production security model. A scoped custom policy is preferable.

### Step 6.3 – Protect the Git repository

The `.gitignore` file excludes:

- Terraform working directories
- Terraform state files
- Terraform variable files
- Terraform plan files
- Private keys
- Credential CSV files
- Environment files
- Terraform crash logs

The `.terraform.lock.hcl` file is intentionally retained for version consistency.

### Phase 6 status

- Dedicated IAM user created.
- IAM group created.
- AWS CLI authentication verified.
- Required service policies attached.
- Git ignore rules reviewed and updated.

**Next:** Create and secure the S3 remote state bucket in `us-west-2`.