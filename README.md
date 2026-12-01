# AWS VPC + Application Load Balancer + Auto Scaling with Terraform

A hands-on AWS Infrastructure as Code project demonstrating a secure, multi-AZ application architecture using Terraform.

This project provisions an AWS VPC across two Availability Zones, public and private subnets, an Internet Gateway, a NAT Gateway, a Bastion Host, an internet-facing Application Load Balancer, private EC2 application instances, an Auto Scaling Group, CPU-based target tracking, CloudWatch monitoring, and remote Terraform state management using Amazon S3.

The objective is to understand how AWS services work together, how to provision infrastructure using Terraform, how to verify the deployment, how to troubleshoot common issues, and how to clean up resources responsibly.

---

## Table of Contents

1. Project Overview
2. Why Do We Need This Use Case?
3. Architecture and Design Decisions
4. Prerequisites
5. Project Structure
6. Step-by-Step Implementation
7. AWS Console Verification
8. Application Load Balancer Testing
9. Auto Scaling and CPU Load Testing
10. CloudWatch Monitoring
11. Troubleshooting and Lessons Learned
12. Infrastructure Cleanup
13. Conclusion
14. Challenge Questions and Learning Review
15. Project Repository
16. Technologies Used
17. Disclaimer

---

## 1. Project Overview

### What are we building?

We are building an AWS infrastructure in which:

1. An internet-facing Application Load Balancer receives HTTP requests.
2. The ALB forwards requests to healthy application instances.
3. Application instances run inside private subnets.
4. A Bastion Host provides controlled SSH access to private instances.
5. An Auto Scaling Group maintains the required number of application instances.
6. A CPU target tracking policy adjusts capacity based on configured utilization.
7. CloudWatch provides visibility into CPU utilization and scaling-related metrics.
8. Terraform provisions and manages the infrastructure.

### Project configuration

| Component | Configuration |
|---|---|
| AWS Region | `us-west-2` (Oregon) |
| Availability Zones | `us-west-2a`, `us-west-2b` |
| Project name | `vpc-alb-asg-lab` |
| AWS CLI profile | `vpc-alb-asg-lab` |
| VPC CIDR | `10.0.0.0/16` |
| Public Subnet 1 | `10.0.1.0/24` |
| Public Subnet 2 | `10.0.2.0/24` |
| Private Subnet 1 | `10.0.11.0/24` |
| Private Subnet 2 | `10.0.12.0/24` |
| EC2 key pair | `vpc-alb-asg-lab-key` |
| AMI | Ubuntu 24.04 |
| Instance type | `t3.micro` |
| Root volume | 8 GiB gp3 |
| ASG minimum | 2 |
| ASG desired | 2 |
| ASG maximum | 4 |
| CPU target tracking | 50% |
| Instance warmup | 180 seconds |

### Important project status

The infrastructure has been deployed and tested during this learning project. It was subsequently destroyed and recreated during troubleshooting. Always check the current Terraform state and AWS Console before assuming whether resources are running.

AWS resources such as NAT Gateways, EC2 instances, Application Load Balancers, and Elastic IPs may incur charges while they exist.

---

## 2. Why Do We Need This Use Case?

Imagine deploying a web application on a single EC2 instance.

Initially, the application may work perfectly. However, as the number of users increases:

- The server may experience high CPU utilization.
- The application may become slow.
- If the instance fails, the application may become unavailable.
- Manually adding and removing instances becomes difficult.
- Exposing application servers directly to the internet increases the attack surface.

In a real-world cloud environment, we need an architecture that separates public-facing components from application resources, distributes incoming traffic, and adjusts application capacity.

This is where AWS networking, load balancing, Auto Scaling, and Infrastructure as Code become useful.

### When do we need this architecture?

This architecture is useful when:

- An application needs to handle incoming HTTP traffic.
- Application servers should not be directly accessible from the public internet.
- Traffic needs to be distributed across multiple application instances.
- Application capacity should adjust based on demand.
- Unhealthy application instances should be replaced automatically.
- Infrastructure needs to be reproducible and version-controlled.

**Real-world example:** Consider an online shopping application during a sale. During normal hours, two application instances may be sufficient. During a major sale, traffic may increase significantly. The ALB distributes requests across healthy instances, while an Auto Scaling Group can add instances when its configured scaling conditions are met.

---

## 3. Architecture and Design Decisions

### 3.1 High-Level Architecture

The infrastructure is deployed in the AWS Oregon region (`us-west-2`) across two Availability Zones.

```mermaid
flowchart TB
    Internet((Internet))

    subgraph AWS["AWS Region: us-west-2"]
        subgraph VPC["VPC: 10.0.0.0/16"]
            IGW["Internet Gateway"]

            subgraph AZ1["Availability Zone: us-west-2a"]
                PUB1["Public Subnet<br/>10.0.1.0/24"]
                ALB["Application Load Balancer"]
                BASTION["Bastion EC2"]
                NAT["NAT Gateway + Elastic IP"]
                PRIV1["Private Subnet<br/>10.0.11.0/24"]
                APP1["Application EC2"]
            end

            subgraph AZ2["Availability Zone: us-west-2b"]
                PUB2["Public Subnet<br/>10.0.2.0/24"]
                PRIV2["Private Subnet<br/>10.0.12.0/24"]
                APP2["Application EC2"]
            end

            TG["Application Target Group"]
            ASG["Auto Scaling Group"]
            CW["CloudWatch Dashboard<br/>and Target Tracking"]
            S3["Amazon S3<br/>Terraform Remote State"]
        end
    end

    Internet --> IGW
    IGW --> ALB
    IGW --> BASTION
    ALB --> TG
    TG --> APP1
    TG --> APP2
    ASG --> APP1
    ASG --> APP2
    PRIV1 --> NAT
    PRIV2 --> NAT
    NAT --> IGW
    BASTION -. SSH .-> APP1
    BASTION -. SSH .-> APP2
    ASG --> CW
    Terraform["Terraform"] --> VPC
    Terraform --> S3
```

The diagram represents the logical architecture. It does not mean that every component is currently running.

### 3.2 Network Design

| Component | Configuration |
|---|---|
| AWS Region | `us-west-2` |
| Availability Zones | `us-west-2a`, `us-west-2b` |
| VPC CIDR | `10.0.0.0/16` |
| Public Subnet 1 | `10.0.1.0/24` |
| Public Subnet 2 | `10.0.2.0/24` |
| Private Subnet 1 | `10.0.11.0/24` |
| Private Subnet 2 | `10.0.12.0/24` |
| Internet Gateway | 1 |
| NAT Gateway | 1 |
| Elastic IP | 1 |

### 3.3 Public and Private Subnets

**Public subnets**

- Application Load Balancer.
- Bastion EC2 instance.
- NAT Gateway in the first public subnet.

**Private subnets**

- Application EC2 instances managed by the Auto Scaling Group.

Private route tables direct internet-bound traffic through the NAT Gateway.

### 3.4 Traffic Flow

1. A user sends an HTTP request to the ALB DNS endpoint.
2. The ALB receives the request on port 80.
3. The ALB forwards the request to its target group.
4. The target group routes traffic to healthy application instances.
5. The NGINX application responds.
6. The response travels through the ALB back to the user.

### 3.5 Security Design

| Resource | Inbound rule | Purpose |
|---|---|---|
| ALB Security Group | HTTP 80 from internet | Receive application requests |
| Application Security Group | HTTP 80 from ALB Security Group | Accept application traffic |
| Application Security Group | SSH 22 from Bastion Security Group | Allow controlled administration |
| Bastion Security Group | SSH 22 from administrator `/32` CIDR | Restrict SSH access |

Application instances do not require public IP addresses.

### 3.6 Compute and Auto Scaling

| Component | Configuration |
|---|---|
| AMI | Ubuntu 24.04 |
| Instance type | `t3.micro` |
| Root volume | 8 GiB gp3 |
| Volume encryption | Enabled |
| Metadata service | IMDSv2 required |
| ASG minimum | 2 |
| ASG desired | 2 |
| ASG maximum | 4 |
| CPU target tracking | 50% |
| Instance warmup | 180 seconds |
| ALB protocol | HTTP |
| Application port | 80 |

The Launch Template installs NGINX and `stress-ng` using EC2 user data.

### 3.7 Design Decisions and Trade-offs

| Design decision | Reason | Limitation |
|---|---|---|
| Two Availability Zones | Distribute resources across AZs | Does not guarantee application-level resilience by itself |
| Public ALB | Public application entry point | HTTP is not encrypted |
| Private application instances | Reduce direct internet exposure | Require controlled administration access |
| One shared NAT Gateway | Reduce lab cost | Single point of failure and possible cross-AZ data charges |
| Bastion Host | Controlled SSH access | Requires secure key and access management |
| Auto Scaling Group | Maintains and adjusts capacity | Scaling depends on policy and metric behavior |
| S3 backend | Centralized Terraform state | Requires appropriate bucket access and protection |

Production environments may use multiple NAT Gateways, HTTPS with ACM certificates, least-privilege IAM permissions, additional monitoring, and more comprehensive application health checks.

---

## 4. Prerequisites

Before starting, we need the following tools and access.

### 4.1 IAM Setup — User, Group, Permissions and Access Key

For this project, we created a dedicated IAM user group:

```text
VPC-ALB-ASG-Terraform-Lab
```

The IAM setup involved:

1. Creating the IAM user group.
2. Attaching the required AWS service permissions to the group.
3. Creating a dedicated IAM user.
4. Adding the IAM user to the group.
5. Generating an access key for AWS CLI authentication.
6. Configuring a separate AWS CLI profile named `vpc-alb-asg-lab`.

The learning lab used broad permissions across:

- EC2
- S3
- VPC
- Auto Scaling
- CloudWatch
- Elastic Load Balancing
- IAM

These permissions were used for the learning exercise. Production environments should use least-privilege permissions.

**Security:** Never display or commit AWS access keys, secret keys, access-key CSV files, or credentials.

### 4.2 Required Tools

| Tool | Purpose |
|---|---|
| AWS Account | Create AWS resources |
| AWS CLI | Interact with AWS |
| Terraform | Provision infrastructure |
| Git | Version control |
| GitHub | Store project code |
| WSL Ubuntu | Linux development environment |
| SSH client | Connect to EC2 instances |

### 4.3 Verify Installed Tools

```bash
terraform version
aws --version
git --version
```

The Terraform version used for this project was:

```text
Terraform v1.17.2
```

### 4.4 Configure the AWS CLI Profile

Run:

```bash
aws configure --profile vpc-alb-asg-lab
```

The AWS CLI prompts for:

- AWS Access Key ID
- AWS Secret Access Key
- Default region name
- Default output format

Enter your credentials locally. Do not include them in a video or screenshot.

Set the project environment:

```bash
export AWS_PROFILE=vpc-alb-asg-lab
export AWS_DEFAULT_REGION=us-west-2
```

Verify the authenticated identity:

```bash
aws sts get-caller-identity
```

This confirms which AWS identity and account the CLI is using.

### 4.5 Verify Available Availability Zones

```bash
aws ec2 describe-availability-zones \
  --query 'AvailabilityZones[*].ZoneName' \
  --output table
```

We use:

```text
us-west-2a
us-west-2b
```

### 4.6 Security Before Recording

Never display these items in the video:

- AWS access key ID.
- AWS secret access key.
- Access-key CSV file.
- Private PEM file contents.
- Terraform state contents.
- Sensitive `terraform.tfvars` values.

The key-pair creation command will save the private key directly to a file. It will not print the PEM contents to the terminal.

---

## 5. Project Structure

The project directory is:

```bash
cd ~/projects/aws-vpc-alb-asg-terraform
```

Check the directory:

```bash
pwd
ls -la
```

The project contains these Terraform configuration files:

| File | Responsibility |
|---|---|
| `versions.tf` | Terraform and provider version requirements |
| `provider.tf` | AWS provider configuration |
| `backend.tf` | S3 remote state backend |
| `variables.tf` | Input variables |
| `outputs.tf` | Terraform outputs |
| `vpc.tf` | VPC creation |
| `subnets.tf` | Public and private subnets |
| `internet-gateway.tf` | Internet Gateway |
| `nat-gateway.tf` | NAT Gateway and Elastic IP |
| `route-tables.tf` | Public and private routing |
| `security-groups.tf` | Security group rules |
| `bastion.tf` | Bastion EC2 instance |
| `iam.tf` | IAM role and instance profile |
| `launch-template.tf` | Application instance configuration |
| `alb.tf` | Application Load Balancer and target group |
| `autoscaling.tf` | Auto Scaling Group and scaling policy |
| `cloudwatch.tf` | CloudWatch dashboard |

### 5.1 Git Ignore

The project excludes generated and sensitive local files.

Example `.gitignore` entries:

<<<<<<< Updated upstream
This approach helps us understand the complete infrastructure lifecycle rather than simply executing commands.

---

## 4. Prerequisites

Before starting, we need the following tools and access.

### 4.1 IAM Setup – User, Group, Permissions and Access Key

For this project, we created a dedicated IAM user group named `VPC-ALB-ASG-Terraform-Lab`.

The setup involved:

- Creating the IAM user group.
- Attaching the required AWS service permissions to the group.
- Creating a dedicated IAM user and adding the user to the group.
- Generating an access key for AWS CLI authentication.
- Configuring a separate AWS CLI profile named `vpc-alb-asg-lab`.

### 4.2 Required Tools

| Tool | Purpose |
|---|---|
| AWS Account | Create AWS resources |
| AWS CLI | Interact with AWS from the terminal |
| Terraform | Provision infrastructure as code |
| Git | Version control |
| GitHub | Store project code |
| WSL Ubuntu | Linux development environment |
| SSH client | Connect to EC2 instances |

### 4.3 Verify Terraform

**What are we doing?**

We are checking whether Terraform is installed and available.

**Command:**

```bash
terraform version
```

**Expected result:** Terraform should display the installed version.

The version used for this project was:

```text
Terraform v1.17.2
```

### 4.4 Verify AWS CLI

**Command:**

```bash
aws --version
```

The AWS CLI version should be displayed.

### 4.5 Verify Git

```bash
git --version
```

### 4.6 AWS Permissions

For this learning lab, we used a dedicated IAM user and an IAM group named:

```text
VPC-ALB-ASG-Terraform-Lab
```

The group was configured with broad permissions across services used by the project, including:

- EC2
- S3
- VPC
- Auto Scaling
- CloudWatch
- Elastic Load Balancing
- IAM

These permissions were used to complete the learning exercise.

**Security note:** Broad service-level full-access policies are not recommended for production. Production environments should use least-privilege policies that grant only the actions and resources required.

### 4.7 Configure AWS CLI Profile

We used a separate AWS CLI profile for this project.

```bash
aws configure --profile vpc-alb-asg-lab
```

The AWS CLI prompts for:

- AWS Access Key ID
- AWS Secret Access Key
- Default region name
- Default output format

Use your own credentials locally. Never commit credentials to GitHub or include them in screenshots.

Set the project environment:

```bash
export AWS_PROFILE=vpc-alb-asg-lab
export AWS_DEFAULT_REGION=us-west-2
```

Verify the authenticated AWS identity:

```bash
aws sts get-caller-identity \
  --profile vpc-alb-asg-lab \
  --region us-west-2
```

**Why do we verify this?**

It confirms which AWS identity and account the CLI is using before we create infrastructure.

---

## 5. Advantages and Limitations

### Advantages

1. **Infrastructure as Code:** Infrastructure is defined and version-controlled using Terraform.
2. **Network isolation:** Public-facing and private application components are separated.
3. **Controlled access:** Security groups restrict communication between infrastructure layers.
4. **Load balancing:** Incoming HTTP requests are distributed across healthy targets.
5. **Auto Scaling:** The ASG can adjust application capacity according to its configured scaling policy.
6. **Health-based replacement:** Unhealthy instances can be replaced automatically by the ASG.
7. **Monitoring:** CloudWatch provides visibility into CPU utilization and scaling-related metrics.
8. **Remote state:** S3 provides centralized Terraform state storage and native locking.

### Limitations

1. **Single NAT Gateway:** The NAT Gateway is a potential single point of failure and can introduce cross-AZ data charges.
2. **HTTP only:** The lab uses HTTP port 80 and does not implement HTTPS.
3. **Bastion dependency:** SSH administration depends on the availability and security of the bastion host.
4. **Lab IAM permissions:** The IAM group used broad permissions rather than a production least-privilege policy.
5. **Basic application:** NGINX is used to demonstrate infrastructure behavior, not a complete production application.
6. **Scaling validation:** The CPU-based policy was configured and load was generated, but a CPU-triggered scale-out or scale-in event was not confirmed in the recorded activity history.
7. **Cost:** NAT Gateway, EC2, ALB, EBS, and other AWS resources can generate charges.
=======
```gitignore
.terraform/
*.tfstate
*.tfstate.*
*.tfvars
*.pem
*.csv
crash.log
terraform.tfplan
tfplan
```

Review the actual `.gitignore` in the repository before committing.
>>>>>>> Stashed changes

---

## 6. Step-by-Step Implementation

### Phase 1 — Prepare the Environment

**Frame — What are we doing?**

We verify Terraform, AWS CLI, and Git. We prepare the AWS CLI profile and confirm the AWS account identity.

**Lead — Why are we doing it?**

Before creating resources, we must ensure our tools are installed and the CLI is authenticated against the intended AWS account.

**Operate — Commands**

```bash
terraform version
aws --version
git --version
```

Set the AWS profile and region:

```bash
export AWS_PROFILE=vpc-alb-asg-lab
export AWS_DEFAULT_REGION=us-west-2
```

Verify identity:

```bash
aws sts get-caller-identity
```

Verify Availability Zones:

```bash
aws ec2 describe-availability-zones \
  --query 'AvailabilityZones[*].ZoneName' \
  --output table
```

**Wrap — Verification**

We confirmed the installed tools, AWS identity, and Availability Zones before proceeding.

---

### Phase 2 — Create IAM Group and Dedicated IAM User

**Frame — What are we doing?**

We create a dedicated IAM group and a separate IAM user for the Terraform lab.

**Lead — Why are we doing it?**

A dedicated identity separates project access from other AWS activities.

**Operate — AWS Console steps**

1. Open the IAM service.
2. Create a group named `VPC-ALB-ASG-Terraform-Lab`.
3. Attach the permissions required for the learning lab.
4. Create the dedicated IAM user.
5. Add the user to the IAM group.
6. Create an access key for local AWS CLI use.
7. Select the Command Line Interface (CLI) use case.
8. Configure the AWS CLI profile locally.

**Wrap — Verification**

Verify that the IAM user belongs to the group and that the AWS CLI profile can authenticate.

**Screenshots**

- `screenshots/2-1-create-a-new-group.png`
- `screenshots/2-2-attach-permissions.png`
- `screenshots/2-3-created-the-new-group.png`
- `screenshots/2-4-permissions-across-several-aws-services-selected.png`
- `screenshots/3-1-create-iam-users.png`
- `screenshots/3-2-create-a-separate-iam-user.png`
- `screenshots/3-3-set-permissions.png`
- `screenshots/3-4-ready-for-review.png`
- `screenshots/3-5-created-user.png`
- `screenshots/3-6-create-access-key.png`
- `screenshots/3-7-select-command-line-interface-(cli).png`
- `screenshots/3-8-description-tag-value.png`
- `screenshots/3-9-created-access-key.png`
- `screenshots/3-10-aws-displays-the-secret-access-key.png`
- `screenshots/3-11-configure-wsl-ubuntu.png`
- `screenshots/3-12-aws-cli-configuration.png`

Do not publish screenshots that expose credentials.

---

### Phase 3 — Prepare the Terraform Project and S3 Backend

**Frame — What are we doing?**

We prepare the project directory, configure Terraform, and establish a remote S3 backend for Terraform state.

**Lead — Why are we doing it?**

Terraform state records the relationship between Terraform configuration and actual AWS resources.

A remote backend centralizes state storage and supports coordinated infrastructure management.

**Operate — Prepare the project**

```bash
cd ~/projects/aws-vpc-alb-asg-terraform
pwd
ls -la
```

The S3 backend configuration follows this pattern:

```hcl
terraform {
  backend "s3" {
    bucket       = "YOUR_S3_BUCKET_NAME"
    key          = "aws-vpc-alb-asg-terraform/terraform.tfstate"
    region       = "us-west-2"
    encrypt      = true
    use_lockfile = true
  }
}
```

Replace `YOUR_S3_BUCKET_NAME` with the actual bucket configured for your environment.

The bucket used in this project was:

```text
vpc-alb-asg-tfstate-1795857797-26538
```

The state key is:

```text
aws-vpc-alb-asg-terraform/terraform.tfstate
```

**Why use `use_lockfile = true`?**

It enables native S3 state locking so concurrent Terraform operations can coordinate access to the state file.

We do not use DynamoDB for state locking in this project.

**Inspect the configuration**

```bash
cat backend.tf
cat versions.tf
cat provider.tf
```

**Important backend note**

The S3 bucket must exist before Terraform can initialize the S3 backend. The backend bucket is separate from the VPC, ALB, Bastion, and application infrastructure.

Keep the actual bucket name in your local backend configuration. Use a placeholder in the public repository if required by your project documentation.

**Wrap — Verification**

We verified the S3 backend configuration, Terraform version requirements, provider configuration, and local Git exclusions.

---

### Phase 4 — Configure Terraform Variables and SSH Access Details

**Frame — What are we doing?**

We prepare the Terraform input variables and identify the administrator's current public IP address.

The EC2 key pair will be created later, after reviewing the Terraform plan and before applying it.

**Lead — Why are we doing it?**

The Bastion Host needs controlled SSH access. We restrict inbound SSH to the administrator's public IP using a `/32` CIDR.

**Operate — Check the current public IP**

Run this from the local terminal:

```bash
curl -4 https://checkip.amazonaws.com
```

Set a variable to display the current address and CIDR:

```bash
MY_PUBLIC_IP=$(curl -4 -s https://checkip.amazonaws.com | tr -d '\n')

echo "Current public IP: $MY_PUBLIC_IP"
echo "SSH source CIDR: $MY_PUBLIC_IP/32"
```

A `/32` CIDR identifies one IPv4 address.

**Configure `terraform.tfvars`**

Use the actual variable names defined in `variables.tf`.

For example:

```hcl
aws_region       = "us-west-2"
key_pair         = "vpc-alb-asg-lab-key"
allowed_ssh_cidr = "YOUR_PUBLIC_IP/32"
```

The exact variable names must match the project's Terraform configuration.

Do not commit `terraform.tfvars` if it contains environment-specific or sensitive values.

**Format Terraform files**

```bash
terraform fmt -recursive
```

**Wrap — Verification**

We confirmed the project variables, key-pair name, and administrator SSH CIDR.

---

### Phase 5 — Initialize, Validate, and Plan Terraform

**Frame — What are we doing?**

We initialize Terraform, validate the configuration, review provider dependencies, and generate an execution plan.

**Lead — Why are we doing it?**

- `terraform init` prepares the backend and downloads the required provider plugins.
- `terraform validate` checks the configuration.
- `terraform plan` shows what Terraform intends to create or modify.

**Operate — Initialize Terraform**

```bash
terraform init
```

For an unchanged project directory, provider lock file, and backend configuration, initialization normally does not need to be repeated.

Run `terraform init` again if the backend configuration or required provider/module setup has changed, or if the local initialization directory needs to be re-created.

**Validate configuration**

```bash
terraform validate
```

Expected:

```text
Success! The configuration is valid.
```

**Check formatting**

```bash
terraform fmt -check -recursive
```

**Check the provider lock file**

```bash
ls -l .terraform.lock.hcl
```

**Generate the plan**

```bash
terraform plan -out=tfplan
```

Review the saved plan:

```bash
terraform show -no-color tfplan
```

Review the plan summary:

```bash
terraform show -no-color tfplan | tail -n 30
```

During the original deployment, the plan showed 28 resources to add.

**Important:** We do not apply the plan yet. First, we create and verify the EC2 key pair in the next phase.

**Wrap — Verification**

We confirmed that the configuration was valid and reviewed the resources Terraform intended to create.

---

### Phase 6 — Create and Verify the EC2 Key Pair

**This is a required step before `terraform apply`. Do not skip it.**

**Frame — What are we doing?**

We create the EC2 key pair in AWS and save the private key locally.

**Lead — Why are we doing it?**

The Bastion Host and private application instances use the EC2 key pair specified in the Terraform configuration.

The private key must correspond to the public key registered with AWS. Otherwise, SSH authentication will fail with:

```text
Permission denied (publickey).
```

We create the key pair after reviewing the Terraform plan but before applying it.

**Operate — Step 1: Confirm the key pair does not already exist**

Run from the local terminal:

```bash
aws ec2 describe-key-pairs \
  --key-names vpc-alb-asg-lab-key \
  --query "KeyPairs[*].[KeyName,KeyFingerprint]" \
  --output table
```

If AWS reports:

```text
InvalidKeyPair.NotFound
```

the key pair is absent and can be created.

If the key pair already exists, do not create another key with the same name. First determine whether it is the correct key pair and whether the local private key matches it.

**Step 2: Prepare the local SSH directory**

```bash
mkdir -p ~/.ssh
chmod 700 ~/.ssh
```

If an old local PEM file exists and you have confirmed it is the file you intend to replace, make it writable before redirecting new key material into it:

```bash
chmod 600 ~/.ssh/vpc-alb-asg-lab-key.pem
```

**Step 3: Create the AWS key pair and save its private key**

Run this command from your local terminal:

```bash
aws ec2 create-key-pair \
  --key-name vpc-alb-asg-lab-key \
  --key-type rsa \
  --key-format pem \
  --query "KeyMaterial" \
  --output text > ~/.ssh/vpc-alb-asg-lab-key.pem
```

The private key is redirected directly into the local PEM file. It is not printed in the terminal.

**Step 4: Secure the private key**

```bash
chmod 400 ~/.ssh/vpc-alb-asg-lab-key.pem
```

Verify file permissions without displaying its contents:

```bash
ls -l ~/.ssh/vpc-alb-asg-lab-key.pem
```

Expected permission:

```text
-r-------- 
```

**Step 5: Generate the public key from the local PEM**

```bash
ssh-keygen -y \
  -f ~/.ssh/vpc-alb-asg-lab-key.pem \
  > /tmp/local-key.pub
```

**Step 6: Retrieve the public key registered in AWS**

```bash
aws ec2 describe-key-pairs \
  --key-names vpc-alb-asg-lab-key \
  --include-public-key \
  --query "KeyPairs[0].PublicKey" \
  --output text > /tmp/aws-key.pub
```

**Step 7: Normalize and compare both public keys**

AWS may include a key comment and an additional newline. To compare the actual key type and public-key data, run:

```bash
awk 'NF >= 2 {print $1, $2}' /tmp/aws-key.pub > /tmp/aws-key-normalized.pub

awk 'NF >= 2 {print $1, $2}' /tmp/local-key.pub > /tmp/local-key-normalized.pub
```

Now compare:

```bash
diff -s /tmp/aws-key-normalized.pub /tmp/local-key-normalized.pub
```

Expected result:

```text
Files /tmp/aws-key-normalized.pub and /tmp/local-key-normalized.pub are identical
```

**This verification is essential.** It confirms that the local PEM file corresponds to the public key registered in AWS.

Do not display the PEM file contents using `cat`.

**Step 8: Confirm the key pair in AWS**

```bash
aws ec2 describe-key-pairs \
  --key-names vpc-alb-asg-lab-key \
  --query "KeyPairs[0].[KeyName,KeyFingerprint]" \
  --output table
```

**Wrap — Verification**

We confirmed:

- The AWS key pair exists.
- The local PEM file exists.
- The PEM file has restricted permissions.
- The public key derived from the local PEM matches the public key registered in AWS.

Only after these checks do we continue to Terraform apply.

---

### Phase 7 — Apply Terraform and Deploy the Infrastructure

**Frame — What are we doing?**

We apply the reviewed Terraform plan to provision the AWS infrastructure.

**Lead — Why are we doing it?**

The apply operation creates the resources defined in the Terraform configuration.

The key pair has already been created and verified, so EC2 resources can reference the correct key pair.

**Operate — Apply the saved plan**

```bash
terraform apply tfplan
```

Terraform uses the saved plan. Review the command and the plan file before execution.

If the Terraform configuration or inputs have changed since the plan was created, generate and review a fresh plan instead:

```bash
terraform plan -out=tfplan
```

Then create and apply the reviewed plan.

**Cost warning:** Applying the configuration creates billable AWS resources.

During the original deployment, Terraform reported:

```text
Apply complete! Resources: 28 added, 0 changed, 0 destroyed.
```

**Review Terraform outputs**

```bash
terraform output
```

**List Terraform-managed resources**

```bash
terraform state list
```

**Wrap — Verification**

We confirmed that Terraform completed the deployment and created the resources defined in the plan.

---

### Phase 8 — Verify the Current Public IP and Bastion SSH Inbound Rule

**Frame — What are we doing?**

We check the current public IP address and confirm that the Bastion Security Group permits SSH from that address.

**Lead — Why are we doing it?**

The Bastion SSH inbound rule is restricted to the administrator's public IP address using `/32`.

If the public IP changes, SSH may time out even when the Bastion instance is healthy.

**Operate — Step 1: Check the current public IP**

Run on the local terminal:

```bash
MY_PUBLIC_IP=$(curl -4 -s https://checkip.amazonaws.com | tr -d '\n')

echo "Current public IP: $MY_PUBLIC_IP"
echo "Required SSH CIDR: $MY_PUBLIC_IP/32"
```

**Step 2: Find the Bastion Security Group**

```bash
aws ec2 describe-security-groups \
  --filters "Name=tag:Name,Values=vpc-alb-asg-lab-bastion-sg" \
  --query "SecurityGroups[*].[GroupId,GroupName]" \
  --output table
```

If the tag filter does not return a result, inspect the security groups in the VPC using the AWS Console or the VPC ID.

**Step 3: Inspect inbound rules**

Replace `YOUR_BASTION_SG_ID` with the actual security group ID returned above.

```bash
aws ec2 describe-security-groups \
  --group-ids YOUR_BASTION_SG_ID \
  --query "SecurityGroups[0].IpPermissions" \
  --output json
```

**Step 4: Verify the SSH rule**

The expected rule is:

| Setting | Expected value |
|---|---|
| Type | SSH |
| Protocol | TCP |
| Port | 22 |
| Source | Current public IP `/32` |

For example, if the current public IP is `184.35.36.195`, the source must be:

```text
184.35.36.195/32
```

**Step 5: Update the inbound rule if it does not match**

In the AWS Console:

1. Open EC2.
2. Select Security Groups.
3. Select the Bastion Security Group.
4. Open Inbound rules.
5. Choose Edit inbound rules.
6. Find the SSH rule on port 22.
7. Set the source to the current public IP with `/32`.
8. Save the rules.

Do not open SSH to `0.0.0.0/0`.

**Wrap — Verification**

The Bastion Security Group allows SSH from the current administrator IP only.

---

### Phase 9 — Connect to the Bastion Host

**Frame — What are we doing?**

We connect from the local machine to the Bastion Host using SSH.

**Lead — Why are we doing it?**

The Bastion Host is in a public subnet and acts as the controlled entry point to the private application instances.

**Operate — Step 1: Confirm the Bastion public IP**

Use the Terraform output:

```bash
terraform output
```

Or retrieve the Bastion public IP using AWS CLI:

```bash
aws ec2 describe-instances \
  --filters "Name=tag:Name,Values=vpc-alb-asg-lab-bastion" \
  --query "Reservations[].Instances[].[InstanceId,PublicIpAddress,PrivateIpAddress,State.Name]" \
  --output table
```

Use the actual public IP returned by your environment. Public IPs can change when instances are recreated.

**Step 2: Start the SSH agent locally**

Run from the local terminal:

```bash
eval "$(ssh-agent -s)"
```

**Step 3: Add the private key to the SSH agent**

```bash
ssh-add ~/.ssh/vpc-alb-asg-lab-key.pem
```

**Step 4: Verify the key is loaded**

```bash
ssh-add -l
```

The RSA key should appear in the output.

**Step 5: Connect to the Bastion with agent forwarding**

Replace `BASTION_PUBLIC_IP` with the current public IP:

```bash
ssh -A -i ~/.ssh/vpc-alb-asg-lab-key.pem ubuntu@BASTION_PUBLIC_IP
```

The `-A` option enables SSH agent forwarding.

After connecting, the prompt should look similar to:

```text
ubuntu@ip-10-0-1-xx:~$
```

**Step 6: Verify agent forwarding on the Bastion**

Run inside the Bastion:

```bash
ssh-add -l
```

The same RSA key should be listed.

If no identities are listed, agent forwarding is not available. Return to the local terminal and reconnect using the `-A` option.

**Important:** Do not copy the private PEM file to the Bastion. SSH agent forwarding allows the Bastion to use the local SSH agent for authentication without storing the private key on the Bastion.

**Wrap — Verification**

We connected to the Bastion and verified that SSH agent forwarding is working.

---

### Phase 10 — Connect to the Private Application EC2 Instance

**Frame — What are we doing?**

We connect from the Bastion Host to one of the private application instances.

**Lead — Why are we doing it?**

Private application instances do not have public IP addresses. We access them through the Bastion using their private IP addresses.

**Operate — Step 1: Find the private instance IPs**

Run this command from the local terminal, not from the Bastion:

```bash
aws ec2 describe-instances \
  --filters "Name=tag:Name,Values=vpc-alb-asg-lab-app" \
  --query "Reservations[].Instances[].[InstanceId,PrivateIpAddress,KeyName,State.Name]" \
  --output table
```

If the application instances use a different Name tag, inspect the Auto Scaling Group's instances or use the AWS Console.

You can also look up a known private IP from your local terminal:

```bash
aws ec2 describe-instances \
  --filters "Name=private-ip-address,Values=YOUR_PRIVATE_IP" \
  --query "Reservations[].Instances[].[InstanceId,PrivateIpAddress,KeyName,State.Name]" \
  --output table
```

Confirm that the instance uses:

```text
vpc-alb-asg-lab-key
```

**Step 2: Connect from the Bastion**

From the Bastion prompt:

```bash
ssh ubuntu@PRIVATE_INSTANCE_IP
```

For example:

```bash
ssh ubuntu@10.0.12.68
```

The first connection may display a host authenticity prompt. Review the fingerprint and, if it is the expected instance, type:

```text
yes
```

The prompt should now resemble:

```text
ubuntu@ip-10-0-12-xx:~$
```

This confirms that we are inside the private application instance.

**Step 3: Verify the operating system**

```bash
cat /etc/os-release
```

**Step 4: Verify NGINX**

```bash
sudo systemctl status nginx
```

If the service is running, it should show:

```text
active (running)
```

**Step 5: Verify `stress-ng`**

```bash
stress-ng --version
```

The version number should be displayed.

**Step 6: Check CPU resources**

```bash
nproc
```

```bash
top
```

**Step 7: Exit the private instance when finished**

```bash
exit
```

This returns us to the Bastion.

To leave the Bastion:

```bash
exit
```

We return to the local terminal.

**Important terminal distinction**

| Prompt | Where we are |
|---|---|
| `malathi@Deepak:~$` | Local WSL terminal |
| `ubuntu@ip-10-0-1-xx:~$` | Bastion Host |
| `ubuntu@ip-10-0-12-xx:~$` | Private application EC2 |

AWS CLI commands for inspecting AWS resources should be run from the local terminal with the configured AWS profile. We do not need to install AWS CLI on the Bastion for this SSH workflow.

**Wrap — Verification**

We successfully connected to the private instance through the Bastion and verified the operating system, NGINX service, and `stress-ng` installation.

---

### Phase 11 — Generate Controlled CPU Load

**Frame — What are we doing?**

We use `stress-ng` to generate controlled CPU load on an application instance.

**Lead — Why are we doing it?**

This helps us observe CPU utilization and understand how CloudWatch metrics and the Auto Scaling policy work.

**Operate — Generate CPU load**

Run from inside the private application instance:

```bash
stress-ng --cpu 1 --cpu-load 70 --timeout 5m
```

This creates CPU load using one worker for five minutes.

Open another terminal session or use CloudWatch to observe CPU utilization.

If testing a second instance, connect to it through the Bastion and run the same command.

**Important distinction**

Generating CPU load does not automatically prove that the Auto Scaling Group scaled out. We must inspect CloudWatch metrics and Auto Scaling activity history to confirm whether a scaling event occurred.

**Wrap — Verification**

We generated controlled CPU load and reviewed the corresponding monitoring data.

---

### Phase 12 — Discover the Auto Scaling Group Name

**Frame — What are we doing?**

We retrieve the actual Auto Scaling Group name from AWS before checking its activity history.

**Lead — Why are we doing it?**

A command that uses an empty shell variable such as `$ASG_NAME` fails because AWS receives no group name.

We must assign the actual name before using it.

**Operate — Step 1: List Auto Scaling Groups**

Run on the local terminal:

```bash
aws autoscaling describe-auto-scaling-groups \
  --query "AutoScalingGroups[*].[AutoScalingGroupName,MinSize,DesiredCapacity,MaxSize]" \
  --output table
```

Identify the group created for this project.

**Step 2: Assign the actual name**

Copy the exact name returned by the previous command:

```bash
ASG_NAME="PASTE_ACTUAL_AUTO_SCALING_GROUP_NAME_HERE"
```

**Step 3: Verify the variable**

```bash
echo "$ASG_NAME"
```

Make sure it displays the complete Auto Scaling Group name and is not blank.

**Step 4: Review scaling activities**

```bash
aws autoscaling describe-scaling-activities \
  --auto-scaling-group-name "$ASG_NAME" \
  --max-records 10 \
  --output table
```

**Step 5: Review current instances**

```bash
aws autoscaling describe-auto-scaling-groups \
  --auto-scaling-group-names "$ASG_NAME" \
  --query "AutoScalingGroups[0].Instances[*].[InstanceId,AvailabilityZone,LifecycleState,HealthStatus]" \
  --output table
```

**Step 6: Verify ALB target health**

Retrieve the target group ARN:

```bash
aws elbv2 describe-target-groups \
  --query "TargetGroups[*].[TargetGroupName,TargetGroupArn]" \
  --output table
```

Copy the target group ARN and run:

```bash
aws elbv2 describe-target-health \
  --target-group-arn YOUR_TARGET_GROUP_ARN \
  --output table
```

**Wrap — Verification**

We reviewed the Auto Scaling Group capacity, instance health, scaling activity history, and ALB target health.

---

## 7. AWS Console Verification

After deployment, we verify the resources through the AWS Console.

A successful Terraform apply alone does not prove that the application architecture behaves as expected.

### 7.1 VPC and Networking

Verify:

- VPC CIDR.
- Public and private subnets.
- Internet Gateway.
- NAT Gateway.
- Route tables.
- Security groups.
- Network ACLs.

Screenshot references:

- `screenshots/8-1-gui-aws-vpc.png`
- `screenshots/8-1-gui-aws-subnet.png`
- `screenshots/8-1-gui-aws-rtb.png`
- `screenshots/8-1-gui-aws-igw.png`
- `screenshots/8-1-gui-aws-nat.png`
- `screenshots/8-1-gui-aws-sg.png`
- `screenshots/8-1-gui-aws-nacl.png`
- `screenshots/8-1-gui-aws-keypair.png`

### 7.2 EC2 Instances

Verify the Bastion and private application instances in the Oregon region.

Screenshot reference:

- `screenshots/9-1-gui-instances-ec2-us-west-2.png`

### 7.3 Target Groups and Load Balancers

Verify the target group, registered targets, health status, and load balancer listener.

Screenshot references:

- `screenshots/13-1-target-groups.png`
- `screenshots/14-1-load-balancers.png`
- `screenshots/14-2-load-balancers-dns-url.png`

### 7.4 S3 Remote State

Verify the S3 bucket and Terraform state object.

Screenshot references:

- `screenshots/12-1-s3-buckets.png`
- `screenshots/12-2-aws-vpc-alb-asg-terraform-terraform-tfstate-object-in-s3-bucket-vpc-alb-asg-tfstate-1795857797-26538-s3.png`

The S3 backend is separate from the application infrastructure and is retained after the Terraform cleanup.

---

## 8. Application Load Balancer Testing

### What are we testing?

We want to confirm that:

- The ALB receives HTTP requests.
- The target group contains healthy application instances.
- Requests reach the application instances.
- Both instances can serve application traffic.

### Test the HTTP response

Set the ALB URL using the Terraform output:

```bash
ALB_URL=$(terraform output -raw alb_url)
```

Check the response:

```bash
curl -I "$ALB_URL"
```

Expected successful response:

```text
HTTP/1.1 200 OK
```

### Send repeated requests

```bash
for i in {1..10}; do
  curl -s "$ALB_URL"
  echo
done
```

### Verify target health

```bash
aws elbv2 describe-target-groups \
  --query "TargetGroups[*].[TargetGroupName,TargetGroupArn]" \
  --output table
```

Use the returned target group ARN:

```bash
aws elbv2 describe-target-health \
  --target-group-arn YOUR_TARGET_GROUP_ARN \
  --output table
```

### Observed result from the original deployment

| Application instance | Requests served |
|---|---:|
| `ip-10-0-12-187` | 6 |
| `ip-10-0-11-167` | 4 |
| Total | 10 |

This confirms that both application instances served requests through the ALB. It does not establish strict round-robin behavior.

---

## 9. Auto Scaling and CPU Load Testing

### What are we testing?

We want to understand two different Auto Scaling behaviors:

1. **Health-based replacement:** An unhealthy instance is replaced.
2. **Metric-based scaling:** The ASG adjusts capacity based on its scaling policy and metric behavior.

These are not the same operation.

### 9.1 Auto Scaling Configuration

| Setting | Value |
|---|---:|
| Minimum capacity | 2 |
| Desired capacity | 2 |
| Maximum capacity | 4 |
| CPU target | 50% |
| Instance warmup | 180 seconds |

### 9.2 CPU Load Generation

Run inside a private application instance:

```bash
stress-ng --cpu 1 --cpu-load 70 --timeout 5m
```

Review CloudWatch metrics and the Auto Scaling Group activity history.

### 9.3 What Did We Observe?

The original activity history showed:

- The initial desired capacity changed from 0 to 2.
- Two application instances were launched.
- One instance was taken out of service because of an ELB system health check failure.
- The Auto Scaling Group launched a replacement instance.
- The recorded activities completed successfully.

The replacement instance launch was health-based replacement, not evidence of CPU-based scaling.

### 9.4 Important Learning

A CPU target tracking policy being configured does not guarantee that a scaling event will occur during every test.

To confirm CPU-based scaling, verify:

- The relevant metric over the evaluation period.
- Target tracking alarms.
- Auto Scaling activity history.
- Scaling cooldown or warmup behavior.
- Actual desired capacity changes.

**Observed result:** The project demonstrated Auto Scaling Group management and unhealthy instance replacement. A CPU-triggered scale-out or scale-in event was not confirmed in the recorded activity history.

---

## 10. CloudWatch Monitoring

### What are we monitoring?

We use Amazon CloudWatch to inspect Auto Scaling Group average CPU utilization and target tracking alarms.

### Why do we need CloudWatch?

CloudWatch provides visibility into AWS resource metrics.

For Auto Scaling, metrics and alarms help the scaling policy determine when capacity should change.

### What did we configure?

The Terraform configuration created a CloudWatch dashboard for the Auto Scaling Group average CPU metric.

We also reviewed the target tracking alarms managed by the Auto Scaling policy.

### Original observations

During the recorded inspection:

- The ASG average CPU graph showed a peak of approximately 4.32% in the selected six-hour period.
- The target tracking high-side alarm was in the `OK` state at the time of inspection.
- The low-side alarm was in the `In alarm` state at the time of inspection.
- These alarm states were observations at that time, not proof of a CPU scaling event during the earlier stress test.

Target tracking uses managed alarm behavior and dynamic thresholds. The configured target value of 50% should not be assumed to be the exact threshold of every underlying alarm.

Screenshot references:

- `screenshots/10-1-cloudwatch-us-west-2.png`
- `screenshots/10-2-cloudwatch-alarms.png`
- `screenshots/10-3-targettracking-vpc-alb-asg-lab-asg-alarm-verify-the-high-cpu-alarm.png`
- `screenshots/11-1-find-the-alarm.png`
- `screenshots/11-2-auto-scaling-groups.png`
- `screenshots/11-3-gui-cli-auto-scaling-groups.png`
- `screenshots/11-4-graph-after-applying-the-custom-time-range.png`

---

## 11. Troubleshooting and Lessons Learned

Troubleshooting was an important part of this project.

| Area | Observation or issue | Learning |
|---|---|---|
| AWS credentials | Initial Terraform request returned `InvalidClientTokenId` | Verify the active AWS profile and credentials |
| Terraform configuration | Validation identified unsupported target tracking arguments | Check provider resource documentation |
| IAM permissions | Some AWS CLI commands returned AccessDenied | The calling IAM identity needs permission for the requested API action |
| SSM inspection | `ssm:DescribeInstanceInformation` returned AccessDenied | A caller permission failure does not prove the instance-side SSM configuration is broken |
| Target group | An application instance failed an ELB system health check | Verify application availability, health check settings, and target status |
| Auto Scaling | An unhealthy instance was replaced | Health-based replacement is separate from metric-based scaling |
| CPU testing | CPU load was generated, but CPU-triggered scaling was not confirmed | Verify metrics and activity history |
| Terraform state | State was stored remotely in S3 | Secure remote state and use locking |
| Key pair | SSH returned `Permission denied (publickey)` | Verify that the local PEM matches the AWS key pair |
| Bastion SSH | SSH timed out after the administrator's public IP changed | Update the Bastion SSH inbound source to the current public IP `/32` |
| Private EC2 SSH | Direct SSH from Bastion failed because the local key was not forwarded | Use SSH agent forwarding with `ssh -A` |
| Auto Scaling CLI | The command failed because `$ASG_NAME` was empty | Discover the actual ASG name and assign the variable first |

### 11.1 Verify AWS Identity

```bash
aws sts get-caller-identity
```

If AWS API calls fail, confirm the active profile and region.

```bash
echo "$AWS_PROFILE"
echo "$AWS_DEFAULT_REGION"
```

### 11.2 Troubleshoot SSH Timeout

Check the current public IP:

```bash
curl -4 https://checkip.amazonaws.com
```

Check the Bastion Security Group inbound rule. SSH port 22 should allow the current public IP with `/32`.

A timeout commonly indicates a network path or security rule issue.

### 11.3 Troubleshoot `Permission denied (publickey)`

First verify that the local private key corresponds to the AWS key pair.

Generate the local public key:

```bash
ssh-keygen -y -f ~/.ssh/vpc-alb-asg-lab-key.pem > /tmp/local-key.pub
```

Retrieve the AWS public key:

```bash
aws ec2 describe-key-pairs \
  --key-names vpc-alb-asg-lab-key \
  --include-public-key \
  --query "KeyPairs[0].PublicKey" \
  --output text > /tmp/aws-key.pub
```

Normalize and compare:

```bash
awk 'NF >= 2 {print $1, $2}' /tmp/aws-key.pub > /tmp/aws-key-normalized.pub

awk 'NF >= 2 {print $1, $2}' /tmp/local-key.pub > /tmp/local-key-normalized.pub

diff -s /tmp/aws-key-normalized.pub /tmp/local-key-normalized.pub
```

The files must be identical.

Then verify that the private instance uses the expected key pair:

```bash
aws ec2 describe-instances \
  --filters "Name=private-ip-address,Values=YOUR_PRIVATE_IP" \
  --query "Reservations[].Instances[].[InstanceId,KeyName,State.Name]" \
  --output table
```

### 11.4 Troubleshoot SSH Agent Forwarding

On the local machine:

```bash
eval "$(ssh-agent -s)"
ssh-add ~/.ssh/vpc-alb-asg-lab-key.pem
ssh-add -l
```

Connect to the Bastion using:

```bash
ssh -A -i ~/.ssh/vpc-alb-asg-lab-key.pem ubuntu@BASTION_PUBLIC_IP
```

Inside the Bastion:

```bash
ssh-add -l
```

If the key is listed, connect to the private instance:

```bash
ssh ubuntu@PRIVATE_INSTANCE_IP
```

Do not copy the private PEM file to the Bastion.

### 11.5 Troubleshoot Empty Auto Scaling Group Name

The following command fails if `ASG_NAME` is empty:

```bash
aws autoscaling describe-scaling-activities \
  --auto-scaling-group-name "$ASG_NAME" \
  --max-records 10 \
  --output table
```

First retrieve the actual name:

```bash
aws autoscaling describe-auto-scaling-groups \
  --query "AutoScalingGroups[*].AutoScalingGroupName" \
  --output table
```

Assign it:

```bash
ASG_NAME="PASTE_ACTUAL_AUTO_SCALING_GROUP_NAME_HERE"
```

Verify:

```bash
echo "$ASG_NAME"
```

Then run the activity command.

### 11.6 Verify NGINX

On the private application instance:

```bash
sudo systemctl status nginx
```

### 11.7 Verify Terraform State

```bash
terraform state list
terraform output
```

### 11.8 Key Learning

A successful deployment command does not automatically prove that the architecture is working correctly.

We must verify the network, security rules, SSH authentication, application response, target health, Auto Scaling activity, monitoring metrics, and Terraform state.

---

## 12. Infrastructure Cleanup

### Why is cleanup important?

AWS resources can continue to incur charges even after testing is complete.

Examples include:

- NAT Gateway.
- Elastic IP.
- Application Load Balancer.
- EC2 instances.
- EBS volumes.
- Other provisioned services.

### 12.1 Review Terraform-Managed Resources

```bash
terraform state list
```

### 12.2 Review the Destroy Plan

```bash
terraform plan -destroy
```

Review the resources carefully before deleting infrastructure.

### 12.3 Destroy the Terraform-Managed Infrastructure

```bash
terraform destroy
```

Review the proposed changes and type `yes` when prompted.

**Important:** This command destroys Terraform-managed infrastructure. Run it only when you intentionally want to remove the deployed environment.

### 12.4 Verify Cleanup

```bash
terraform state list
```

After successful cleanup, the state list should be empty.

Also inspect the AWS Console to verify that the Auto Scaling Group, EC2 instances, load balancer, NAT Gateway, and VPC resources have been removed.

### 12.5 Retain the S3 Backend

The S3 backend bucket is separate from the application infrastructure.

The project used:

```text
vpc-alb-asg-tfstate-1795857797-26538
```

The state key was:

```text
aws-vpc-alb-asg-terraform/terraform.tfstate
```

The bucket was retained after infrastructure cleanup.

If the bucket is no longer required, review its contents, versions, access controls, and dependencies before deleting it. Do not remove it while another Terraform configuration still depends on it.

---

## 13. Conclusion

Through this project, we built and verified a multi-AZ AWS infrastructure using Terraform.

We learned how to combine VPC networking, public and private subnets, Internet Gateway, NAT Gateway, security groups, Bastion access, an Application Load Balancer, private EC2 instances, an Auto Scaling Group, CPU target tracking, CloudWatch monitoring, and S3 remote state management.

We also learned the importance of verifying the EC2 key pair before deployment, using SSH agent forwarding for private-instance access, checking the administrator's current public IP, and discovering the actual Auto Scaling Group name before running CLI commands.

We distinguished health-based instance replacement from metric-based scaling. Although the CPU target tracking policy was configured and CPU load was generated, the recorded activity history confirmed unhealthy instance replacement rather than a CPU-triggered scaling event.

Most importantly, we followed the infrastructure lifecycle:

**Plan → Create and Verify Key Pair → Provision → Verify → Test → Monitor → Troubleshoot → Clean Up**

This project strengthened my practical understanding of AWS infrastructure, Terraform, networking, security, monitoring, and operational troubleshooting.

---

## 14. Challenge Questions and Learning Review

### 14.1 Networking Fundamentals

**1. Why do we need a VPC?**

A Virtual Private Cloud provides an isolated virtual network in AWS where we can launch and manage resources such as EC2 instances and load balancers.

**In our project:** We created a VPC with CIDR `10.0.0.0/16`.

**2. What is the difference between public and private subnets?**

A public subnet has a route to an Internet Gateway. Resources with suitable public addressing and security rules can communicate with the internet.

A private subnet does not have a direct route to the Internet Gateway.

**In our project:** The ALB and Bastion Host were deployed in public subnets. Application instances were deployed in private subnets.

**3. Why do we need an Internet Gateway?**

An Internet Gateway enables communication between a VPC and the internet.

For a public subnet to use it, the route table needs an appropriate route to the Internet Gateway.

**4. Why does a private subnet need a NAT Gateway for outbound internet access?**

Private instances may need to download packages, updates, and dependencies.

A NAT Gateway allows private instances to initiate outbound internet connections without assigning them public IP addresses.

**5. Why should application instances be placed in private subnets?**

Private subnets reduce direct exposure of application instances to internet-originated traffic.

The ALB acts as the public entry point while application access is restricted through security groups.

### 14.2 Secure Access and Load Balancing

**6. How can we access a private EC2 instance without assigning it a public IP?**

We can use a Bastion Host or AWS Systems Manager Session Manager when the required configuration, connectivity, and permissions are available.

With a Bastion Host, we first connect to the Bastion and then SSH to the private instance using its private IP address.

**In our project:** We used a Bastion Host and SSH agent forwarding.

**7. What is the purpose of a Bastion Host?**

A Bastion Host is a controlled entry point for administering resources in a private network.

It avoids exposing SSH directly on every private application instance.

**8. Why do we use SSH agent forwarding?**

SSH agent forwarding allows the Bastion to use the local SSH agent for authentication to the private instance without copying the private PEM file onto the Bastion.

**9. How does an Application Load Balancer distribute requests?**

An Application Load Balancer operates at Layer 7 of the OSI model. It receives application-level traffic and forwards requests to registered targets according to listener rules and target group configuration.

**10. What is a target group?**

A target group is a logical collection of registered targets that receive traffic from a load balancer.

It defines the target type, protocol, port, and health check configuration.

**11. How does an ALB health check identify an unhealthy application instance?**

The ALB periodically sends health check requests to registered targets.

It evaluates the response using the configured protocol, port, path, timeout, and success-code matcher.

If a target repeatedly fails the configured health checks, it can be marked unhealthy.

### 14.3 Auto Scaling and Monitoring

**12. What is the difference between an Auto Scaling Group and a Launch Template?**

A Launch Template defines how an EC2 instance should be launched, including its AMI, instance type, storage, security groups, IAM profile, and user data.

An Auto Scaling Group manages the number of instances launched using the Launch Template.

**13. What is target tracking scaling?**

Target tracking scaling attempts to maintain a selected metric around a configured target value.

For example, we can configure an ASG to target average CPU utilization of 50%.

When the metric behavior satisfies the scaling policy, the ASG can add or remove instances, subject to its capacity limits and scaling safeguards.

**14. What is the difference between health-based replacement and metric-based scaling?**

Health-based replacement replaces an instance that is considered unhealthy.

Metric-based scaling changes the desired capacity in response to a scaling policy and its metrics.

These are different Auto Scaling behaviors.

**15. Why do we use CloudWatch?**

Amazon CloudWatch provides monitoring through metrics, dashboards, alarms, and logs.

It helps us understand resource behavior and provides metrics used by Auto Scaling policies.

### 14.4 Terraform State and Security

**16. Why should Terraform state be stored remotely?**

Terraform state maps resources in the Terraform configuration to actual infrastructure.

Remote state helps teams share a common state location and coordinate infrastructure operations.

**In our project:** We used an S3 backend to store Terraform state.

**17. What is the purpose of S3 native state locking?**

When multiple Terraform processes attempt to modify the same state, locking helps prevent conflicting operations.

S3 native state locking uses a lock file to coordinate access.

**In our project:**

```hcl
use_lockfile = true
```

We did not use DynamoDB for state locking.

**18. Why should Terraform state files and credentials not be committed to GitHub?**

Terraform state may contain sensitive infrastructure attributes. Credentials and private keys can provide access to cloud resources.

We should exclude Terraform state files, sensitive local variable files, AWS credentials, private SSH keys, and generated files from Git.

### 14.5 Overall Learning Outcome

By completing this project, I gained practical experience with:

- Understanding VPC networking and CIDR addressing.
- Creating public and private subnets across two Availability Zones.
- Configuring Internet Gateway, NAT Gateway, and route tables.
- Implementing security group rules for different infrastructure layers.
- Creating and verifying an EC2 key pair.
- Deploying and accessing private EC2 instances through a Bastion Host.
- Using SSH agent forwarding.
- Configuring an Application Load Balancer and target group.
- Understanding health checks and unhealthy instance replacement.
- Creating Launch Templates and Auto Scaling Groups.
- Configuring CPU target tracking policies.
- Monitoring CPU utilization through CloudWatch.
- Managing Terraform state using S3 and native state locking.
- Verifying AWS resources using the Console and AWS CLI.
- Reviewing Terraform plans and cleaning up infrastructure.

**Final takeaway:** Successful DevOps implementation is not just about provisioning cloud resources. We must understand the architecture, apply appropriate security controls, verify actual behavior, monitor the environment, interpret results correctly, and clean up responsibly.

---

## 15. Project Repository

**GitHub Repository:**

https://github.com/withmalathi/aws-vpc-alb-asg-terraform

The repository contains:

- Terraform configuration files.
- Project README.
- Screenshot evidence.
- Infrastructure implementation details.
- Verification and cleanup documentation.

---

## 16. Technologies Used

| Technology | Usage |
|---|---|
| AWS VPC | Network isolation |
| AWS EC2 | Compute instances |
| AWS IAM | Identity and permissions |
| AWS Internet Gateway | Public internet connectivity |
| AWS NAT Gateway | Private subnet outbound connectivity |
| AWS Application Load Balancer | Application traffic distribution |
| AWS Target Groups | Target registration and health checks |
| AWS Auto Scaling | Instance capacity management |
| AWS CloudWatch | Monitoring and alarms |
| Amazon S3 | Terraform remote state |
| Terraform | Infrastructure as Code |
| AWS CLI | AWS command-line operations |
| Linux Ubuntu | Development and application environment |
| NGINX | Web server |
| stress-ng | Controlled CPU load generation |
| Git and GitHub | Version control and source repository |
| WSL Ubuntu | Local development environment |

---

## 17. Disclaimer

This repository is intended for educational and demonstration purposes.

The infrastructure was deployed in AWS, tested, and subsequently destroyed during cleanup. Screenshots represent the original deployment and verification activities.

The project uses a simplified learning architecture. Before using a similar design in production, review:

- IAM least-privilege permissions.
- HTTPS and certificate management.
- NAT Gateway availability and cost.
- Application health checks.
- Monitoring and alerting.
- Secrets management.
- Network security.
- Terraform state security.
- Backup and disaster recovery requirements.

Always review Terraform plans and potential AWS costs before applying infrastructure changes.

---

**Learn by Building. Understand by Doing.**
