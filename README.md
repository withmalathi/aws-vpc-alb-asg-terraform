# AWS VPC + Application Load Balancer + Auto Scaling with Terraform

**A hands-on AWS Infrastructure as Code project demonstrating a secure, multi-AZ application architecture using Terraform.**

This project provisions an AWS VPC across two Availability Zones, public and private subnets, an Internet Gateway, a NAT Gateway, a bastion host, an internet-facing Application Load Balancer, private EC2 application instances, an Auto Scaling Group, CPU-based target tracking, CloudWatch monitoring, and remote Terraform state management using Amazon S3.

The objective is to understand not only how to provision AWS infrastructure using Terraform, but also how the different AWS services work together, how to verify the deployment, how to troubleshoot issues, and how to clean up resources responsibly.

<details>
<summary><strong>Project status and important information</strong></summary>

- Terraform deployment: Successfully completed.
- Resources created during deployment: 28.
- Resources destroyed during cleanup: 28.
- Terraform state after cleanup: Empty.
- S3 remote state bucket: Retained separately.
- Application Load Balancer: No longer running.
- EC2 application instances: Terminated.

**Important:** This is a completed learning project. The infrastructure has already been destroyed. The deployment and cleanup commands in this README document the original implementation. Running `terraform apply` again will recreate AWS resources and may incur charges.

</details>

---

## Table of Contents

1. [Why Do We Need This Use Case?](#1-why-do-we-need-this-use-case)
2. [When Do We Need This Use Case?](#2-when-do-we-need-this-use-case)
3. [Architecture and Design Decisions](#3-architecture-and-design-decisions)
4. [Prerequisites](#4-prerequisites)
5. [Advantages and Limitations](#5-advantages-and-limitations)
6. [Step-by-Step Implementation](#6-step-by-step-implementation)
7. [AWS Console Verification](#7-aws-console-verification)
8. [Application Load Balancer Testing](#8-application-load-balancer-testing)
9. [Auto Scaling and CPU Load Testing](#9-auto-scaling-and-cpu-load-testing)
10. [CloudWatch Monitoring](#10-cloudwatch-monitoring)
11. [Troubleshooting and Lessons Learned](#11-troubleshooting-and-lessons-learned)
12. [Infrastructure Cleanup](#12-infrastructure-cleanup)
13. [Conclusion](#13-conclusion)
14. [Challenge Questions and Learning Review](#14-challenge-questions-and-learning-review)
15. [Project Repository](#15-project-repository)
16. [Technologies Used](#16-technologies-used)
17. [Disclaimer](#17-disclaimer)

---

## 1. Why Do We Need This Use Case?

Imagine we are deploying a web application on a single EC2 instance.

Initially, the application may work perfectly. However, as the number of users increases, several problems can occur:

- The server may experience high CPU utilization.
- The application may become slow.
- If the instance fails, the application may become unavailable.
- Deploying everything on one public instance increases the exposure of application infrastructure.
- Manually adding and removing instances becomes difficult to manage.

In a real-world cloud environment, we need an architecture that separates public-facing components from application resources, distributes incoming traffic, and can adjust application capacity.

This is where AWS networking, load balancing, Auto Scaling, and Infrastructure as Code become useful.

### What are we building?

We are building an AWS infrastructure in which:

1. An internet-facing Application Load Balancer receives HTTP requests.
2. The ALB forwards requests to healthy application instances.
3. Application instances run inside private subnets.
4. A bastion host provides controlled SSH access to private instances.
5. An Auto Scaling Group maintains the required number of application instances.
6. A CPU target tracking policy is configured to adjust capacity based on utilization.
7. CloudWatch provides visibility into CPU utilization and scaling-related metrics.
8. Terraform provisions and manages the infrastructure.

The entire infrastructure is defined using Terraform instead of creating every resource manually through the AWS Console.

## 2. When Do We Need This Use Case?

This architecture is useful when:

- An application needs to handle incoming HTTP traffic from users.
- Application servers should not be directly accessible from the public internet.
- Traffic needs to be distributed across multiple application instances.
- Application capacity should be adjusted based on demand.
- Unhealthy application instances should be replaced automatically.
- Infrastructure needs to be reproducible and version-controlled.
- Teams need a consistent approach to provisioning cloud environments.

**Real-world example:**

Consider an online shopping application during a sale.

During normal hours, two application instances may be sufficient. During a major sale, traffic may increase significantly.

An Application Load Balancer distributes requests across healthy instances, while an Auto Scaling Group can add instances when its configured scaling conditions are met.

This project demonstrates the infrastructure components needed for that type of architecture.

---

## 3. Architecture and Design Decisions

### 3.1 High-Level Architecture

The infrastructure is deployed in the AWS Oregon region (`us-west-2`) across two Availability Zones.

<details>
<summary><strong>View architecture diagram</strong></summary>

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

</details>

**Architecture diagram (static image for mobile and GitHub preview):**

![AWS VPC architecture with Terraform and Auto Scaling](diagram/aws-vpc-architecture-with-terraform-and-auto-scaling.png)

**Additional architecture view:**

![AWS VPC and Auto Scaling with Terraform](diagram/aws-vpc-and-auto-scaling-with-terraform.png)

![Editable AWS VPC architecture preview](diagram/aws_vpc_architecture_editable-Page-2.drawio.png)

**Note:** The diagrams represent the logical architecture. It does not mean that every component is currently running. The deployed lab has been destroyed.

### 3.2 Network Design

| Component | Configuration |
|---|---|
| AWS Region | `us-west-2` (Oregon) |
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

Public subnets contain resources that need to be reachable through the internet-facing network path.

We deployed:
- Application Load Balancer.
- Bastion EC2 instance.
- NAT Gateway in the first public subnet.

**Private subnets**

Private subnets contain application instances that should not be directly accessible from the public internet.

We deployed:
- Application EC2 instances managed by the Auto Scaling Group.

The private route tables direct internet-bound traffic through the NAT Gateway.

### 3.4 Traffic Flow

The application request flow is:

1. A user sends an HTTP request to the ALB DNS endpoint.
2. The Internet Gateway provides the VPC's internet connectivity.
3. The ALB receives the request on port 80.
4. The ALB forwards the request to its target group.
5. The target group routes traffic to healthy application instances.
6. The application instance running NGINX responds.
7. The response travels back through the ALB to the user.

**Traffic flow visual:**

![AWS networking traffic flow](diagram/aws-networking-traffic-flow-infographic.png)

### 3.5 Security Design

| Resource | Inbound rule | Purpose |
|---|---|---|
| ALB Security Group | HTTP 80 from internet | Receive application requests |
| Application Security Group | HTTP 80 from ALB Security Group | Accept application traffic |
| Application Security Group | SSH 22 from Bastion Security Group | Allow controlled administration |
| Bastion Security Group | SSH 22 from administrator `/32` CIDR | Restrict SSH access |

The application instances do not require public IP addresses.

### 3.6 Compute and Auto Scaling Configuration

| Component | Configuration |
|---|---|
| AMI | Ubuntu 24.04 |
| Instance type | `t3.micro` |
| Root volume | 8 GiB gp3 |
| Volume encryption | Enabled |
| Metadata service | IMDSv2 required |
| Auto Scaling minimum | 2 |
| Auto Scaling desired | 2 |
| Auto Scaling maximum | 4 |
| CPU target tracking | 50% |
| Instance warmup | 180 seconds |
| Load balancer protocol | HTTP |
| Application port | 80 |

The Launch Template installs NGINX and `stress-ng` using EC2 user data.

### 3.7 Design Decisions and Trade-offs

| Design decision | Reason | Limitation |
|---|---|---|
| Two Availability Zones | Distribute resources across AZs | Does not guarantee application-level resilience by itself |
| Public ALB | Provides a public application entry point | HTTP is not encrypted |
| Private application instances | Reduce direct internet exposure | Require controlled administration access |
| One shared NAT Gateway | Reduce lab infrastructure cost | Single point of failure and possible cross-AZ data charges |
| Bastion host | Controlled SSH access | Requires secure key and access management |
| Auto Scaling Group | Maintains and adjusts instance capacity | Scaling depends on policy and metric behavior |
| S3 backend | Centralized Terraform state | Requires appropriate bucket access and protection |

**Production consideration:** A production environment may use multiple NAT Gateways, HTTPS with ACM certificates, stricter IAM permissions, additional monitoring, and more comprehensive application-level health checks.

### 3.8 Terraform Configuration Files

The project contains 17 Terraform configuration files.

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

### 3.9 Implementation and Verification Approach

For each major phase, we follow this learning flow:

- **Frame:** Understand what we are building.
- **Lead:** Understand why the resource is required.
- **Operate:** Implement it using Terraform and AWS CLI.
- **Wrap:** Verify the result and understand what comes next.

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

**Project setup overview:**

![AWS and Terraform project setup](diagram/aws-and-terraform-project-setup.png)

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

The following diagrams help distinguish an IAM role from an EC2 instance profile and explain how they work together.

![IAM role versus instance profile flow](diagram/iam-role-vs-instance-profile-flow.png)

![IAM roles and instance profiles explained](diagram/iam-roles-and-instance-profiles-explained.png)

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

---

## 6. Step-by-Step Implementation

This section documents the implementation from the initial setup through infrastructure verification.

### Phase 1: Verify Tools and Prepare the Environment

**Frame — What are we doing?**

We begin by verifying Terraform, AWS CLI, and Git. We also prepare the AWS CLI profile and check the AWS account identity.

**Lead — Why are we doing it?**

Before creating cloud resources, we must ensure that our tools are installed and that the CLI is authenticated against the intended AWS account.

**Operate — Commands**

```bash
terraform version
aws --version
git --version
```

Configure the AWS CLI profile:

```bash
aws configure --profile vpc-alb-asg-lab
```

Set the environment variables:

```bash
export AWS_PROFILE=vpc-alb-asg-lab
export AWS_DEFAULT_REGION=us-west-2
```

Verify the identity:

```bash
aws sts get-caller-identity \
  --profile vpc-alb-asg-lab \
  --region us-west-2
```

Check available Availability Zones:

```bash
aws ec2 describe-availability-zones \
  --profile vpc-alb-asg-lab \
  --region us-west-2 \
  --query 'AvailabilityZones[*].ZoneName' \
  --output table
```

**Wrap — Verification**

We confirmed the installed tools, AWS identity, and Availability Zones before proceeding.

**Screenshots**

![Verify Terraform and AWS CLI](screenshots/1-verify-terraform-and-aws-cli.png)

---

### Phase 2: Create IAM Group and Dedicated IAM User

**Frame — What are we doing?**

We create a dedicated IAM group and a separate IAM user for the Terraform lab.

**Lead — Why are we doing it?**

Using a dedicated identity helps separate project access from other AWS activities.

**Operate — AWS Console steps**

1. Open the IAM service.
2. Create a group named `VPC-ALB-ASG-Terraform-Lab`.
3. Attach the permissions required for the learning lab.
4. Create the dedicated IAM user.
5. Add the user to the IAM group.
6. Create an access key for local AWS CLI use.
7. Select the Command Line Interface (CLI) use case.
8. Configure the AWS CLI profile locally.

**Important:** Access keys and secret keys must remain private. Never publish them in a repository, README, or screenshot.

**Wrap — Verification**

We verified that the IAM group and user were created and that the AWS CLI profile could authenticate successfully.

**Screenshots**

![Create IAM group](screenshots/2-1-create-a-new-group.png)

![Attach IAM permissions](screenshots/2-2-attach-permissions.png)

![IAM group created](screenshots/2-3-created-the-new-group.png)

![Select AWS service permissions](screenshots/2-4-permissions-across-several-aws-services-selected.png)

![Create IAM users](screenshots/3-1-create-iam-users.png)

![Create a separate IAM user](screenshots/3-2-create-a-separate-iam-user.png)

![Set IAM user permissions](screenshots/3-3-set-permissions.png)

![Review IAM user configuration](screenshots/3-4-ready-for-review.png)

![IAM user created](screenshots/3-5-created-user.png)

![Create access key](screenshots/3-6-create-access-key.png)

![Select CLI use case](screenshots/3-7-select-command-line-interface-%28cli%29.png)

![Access key description](screenshots/3-8-description-tag-value.png)

![Access key created](screenshots/3-9-created-access-key.png)

![AWS secret access key display](screenshots/3-10-aws-displays-the-secret-access-key.png)

![Configure WSL Ubuntu](screenshots/3-11-configure-wsl-ubuntu.png)

![AWS CLI configuration](screenshots/3-12-aws-cli-configuration.png)

---

### Phase 3: Prepare the Terraform Project and S3 Backend

**Frame — What are we doing?**

We prepare the project directory, configure Terraform, and establish a remote S3 backend for Terraform state.

**Lead — Why are we doing it?**

Terraform state records the relationship between our Terraform configuration and the actual AWS resources.

A remote backend helps centralize state storage and supports collaborative infrastructure management.

**Operate — Prepare the project**

Move into the project directory:

```bash
cd ~/projects/aws-vpc-alb-asg-terraform
```

Verify the project location:

```bash
pwd
```

Check the project files:

```bash
ls -la
```

Check the available Availability Zones:

```bash
aws ec2 describe-availability-zones \
  --region us-west-2 \
  --query 'AvailabilityZones[*].ZoneName' \
  --output table
```

**Configure the S3 backend**

The backend configuration uses an S3 bucket and a state key.

The project configuration follows this pattern:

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

Replace `YOUR_S3_BUCKET_NAME` with the bucket configured for your own environment.

The actual project used an S3 bucket with this name:

```text
vpc-alb-asg-tfstate-1795857797-26538
```

**Why do we use `use_lockfile = true`?**

It enables native S3 state locking so concurrent Terraform operations can coordinate access to the state file.

We did not use DynamoDB for state locking.

**Configure `.gitignore`**

The project excludes generated files and sensitive local files.

Examples include:

```gitignore
.terraform/
*.tfstate
*.tfstate.*
*.tfvars
*.pem
*.csv
crash.log
terraform.tfplan
```

Review the actual `.gitignore` in the repository before using it in another environment.

**Inspect Terraform configuration**

```bash
cat backend.tf
cat versions.tf
cat provider.tf
```

**Wrap — Verification**

We verified the S3 backend configuration, Terraform version requirements, AWS provider configuration, and local Git exclusions.

**Screenshots**

![Check Availability Zones](screenshots/4-1-check-available-availability-zones.png)

![Review Git ignore configuration](screenshots/4-2-gitignore.png)

![Create and verify S3 bucket](screenshots/4-3-generate-create-verify-the-s3-bucket.png)

![Secure the S3 bucket](screenshots/4-4-secure-the-s3-bucket-enable-bucket-versioning-block-public-access-enable-default-encryption.png)

![Inspect backend configuration](screenshots/4-5-inspect-the-backend-configuration.png)

![Inspect Terraform version requirements](screenshots/4-6-inspect-the-terraform-version-requirements.png)

![Inspect AWS provider configuration](screenshots/4-7-inspect-the-aws-provider-configuration.png)

---

### Phase 4: Configure SSH Access and Terraform Variables

**Frame — What are we doing?**

We prepare an EC2 key pair, identify the administrator's public IP address, and configure Terraform input variables.

**Lead — Why are we doing it?**

The bastion host needs controlled SSH access. We use a dedicated key pair and restrict inbound SSH access to the administrator's public IP.

**Operate — AWS Console**

Create a dedicated EC2 key pair.

Store the private key securely on your local machine. Do not commit it to GitHub.

Detect the current public IP address using an approved IP-checking service or your preferred network method.

The Terraform configuration uses an administrator CIDR in this format:

```text
YOUR_PUBLIC_IP/32
```

A `/32` CIDR identifies one IPv4 address.

**Configure `terraform.tfvars`**

The project uses a local variable file for environment-specific values.

For example:

```hcl
aws_region  = "us-west-2"
key_pair    = "YOUR_EC2_KEY_PAIR_NAME"
allowed_ssh_cidr = "YOUR_PUBLIC_IP/32"
```

Use the actual variable names and values defined in the repository's `variables.tf`.

Do not commit `terraform.tfvars` if it contains environment-specific or sensitive values.

**Format Terraform files**

```bash
terraform fmt -recursive
```

**Wrap — Verification**

We confirmed that the SSH CIDR was restricted, the key pair was available, and the Terraform configuration files were formatted.

**Screenshots**

![Create EC2 key pair](screenshots/5-1-create-a-dedicated-ec2-key-pair.png)

![Detect public IP](screenshots/5-2-detect-public-ip-address.png)

![Create Terraform variables file](screenshots/5-3-create-terraform-tfvars.png)

![Verify SSH CIDR](screenshots/5-4-verify-the-ssh-cidr.png)

![Terraform formatting](screenshots/5-5-terraform-formatting.png)

![Verify Terraform configuration files](screenshots/5-6-total-17-terraform-configuration-files-are-present.png)

---

### Phase 5: Initialize, Validate, and Plan Terraform

**Frame — What are we doing?**

We initialize Terraform, validate the configuration, review provider dependencies, and generate an execution plan.

**Lead — Why are we doing it?**

Terraform initialization downloads the required provider plugins and prepares the configured backend.

Validation checks whether the Terraform configuration is structurally valid.

The plan helps us review the resources Terraform intends to create or modify before making changes to AWS.

**Operate — Initialize Terraform**

```bash
terraform init
```

**Validate configuration**

```bash
terraform validate
```

Expected result:

```text
Success! The configuration is valid.
```

**Check formatting**

```bash
terraform fmt -check -recursive
```

**Review provider lock file**

```bash
ls -l .terraform.lock.hcl
```

The lock file records the selected provider versions and checksums.

**Review IAM permissions**

Confirm that the IAM identity has the permissions required for the resources and data sources used by the configuration.

**Generate the Terraform plan**

The following command documents the original deployment workflow:

```bash
terraform plan -out=tfplan
```

Review the saved plan:

```bash
terraform show -no-color tfplan
```

Review the plan summary and resource addresses:

```bash
terraform show -no-color tfplan | tail -n 30
```

**Important:** The original deployment plan is historical. Do not apply a stale saved plan. A new plan must be generated and reviewed if the lab is intentionally recreated.

**Wrap — Verification**

During the original deployment, Terraform successfully validated the configuration and generated a plan showing 28 resources to add.

**Screenshots**

![Terraform initialization](screenshots/6-1-terraform-initialization.png)

![Terraform validation](screenshots/6-2-validate-the-terraform-configuration.png)

![Provider lock file](screenshots/6-3-check-the-provider-lock-file.png)

![IAM permissions and policy verification](screenshots/6-4-minimum-required-iam-permission-and-attach-and-verify-policy-to-iam-group.png)

![Terraform plan](screenshots/6-5-terraform-plan.png)

![Review complete resource list](screenshots/6-6-review-the-complete-resource-list.png)

![Review resource addresses and plan summary](screenshots/6-7-show-the-resource-addresses-and-the-plan-summary-without-printing-the-entire-configuration.png)

---

### Phase 6: Deploy and Verify AWS Infrastructure

**Frame — What are we doing?**

We apply the reviewed Terraform configuration to provision the AWS infrastructure.

**Lead — Why are we doing it?**

The apply operation creates the resources defined in the Terraform configuration.

It is the point at which our infrastructure configuration becomes actual AWS resources.

**Operate — Historical deployment command**

The original deployment used:

```bash
terraform apply tfplan
```

**Cost warning:** This command creates billable AWS resources. It is included to document the original implementation, not as a recommendation to recreate the completed lab.

During the original deployment, Terraform reported:

```text
Apply complete! Resources: 28 added, 0 changed, 0 destroyed.
```

Review Terraform outputs:

```bash
terraform output
```

List the resources managed by Terraform:

```bash
terraform state list
```

**Verify the application through the ALB**

During the original deployment, we used the ALB DNS output to access the application.

```bash
curl -I http://YOUR_ALB_DNS_NAME
```

Expected successful HTTP response:

```text
HTTP/1.1 200 OK
```

The actual ALB endpoint was temporary and is no longer active.

**Wrap — Verification**

We confirmed that the original deployment created 28 resources and that the application returned HTTP 200 through the ALB.

**Screenshots**

![Historical Terraform apply](screenshots/6-8-apply-the-plan.png)

![Verify application through load balancer](screenshots/6-9-verify-the-application-through-the-load-balancer.png)

![Verify target group health](screenshots/6-10-verify-target-group-health.png)

![Verify Auto Scaling Group](screenshots/6-11-verify-auto-scaling-group.png)

![Verify load balancing](screenshots/6-12-verify-load-balancing.png)

![Verify CPU target tracking policy](screenshots/6-13-verify-cpu-target-tracking-policy.png)

![Check IAM permissions](screenshots/6-14-check-the-iam-permissions.png)

![Check CPU utilization before scaling test](screenshots/6-15-check-current-cpu-utilization-before-scaling.png)

---

### Phase 7: Access Private EC2 Instances and Generate CPU Load

**Frame — What are we doing?**

We access the bastion host and use it to connect to private application instances.

We also inspect the application instances and generate controlled CPU load.

**Lead — Why are we doing it?**

Private instances do not have public IP addresses. A bastion host provides a controlled administrative entry point.

CPU load generation helps us observe instance metrics and understand how the Auto Scaling policy and CloudWatch monitoring work.

**Operate — Start the SSH agent**

On the local machine:

```bash
eval "$(ssh-agent -s)"
```

Add the private key:

```bash
ssh-add /path/to/YOUR_PRIVATE_KEY.pem
```

Use your actual local key path.

Connect to the bastion:

```bash
ssh -A ubuntu@BASTION_PUBLIC_IP
```

The `-A` option enables SSH agent forwarding.

From the bastion, connect to a private instance:

```bash
ssh ubuntu@PRIVATE_INSTANCE_IP
```

Repeat for the second private instance.

**Check the operating system**

```bash
cat /etc/os-release
```

**Check CPU resources**

```bash
nproc
```

```bash
top
```

**Verify `stress-ng`**

```bash
stress-ng --version
```

**Generate controlled CPU load**

The recorded lab used:

```bash
stress-ng --cpu 1 --cpu-load 70 --timeout 5m
```

Run the test only when intentionally recreating the lab and monitoring the environment.

This command creates CPU load for five minutes on one CPU worker.

**Important distinction**

Generating CPU load does not automatically prove that the Auto Scaling Group scaled out. We must inspect the actual CloudWatch metrics and Auto Scaling activity history to confirm whether a scaling event occurred.

**Wrap — Verification**

We successfully accessed the private instances through the bastion host, checked CPU resources, verified the stress tool, and generated controlled CPU load.

**Screenshots**

![Add private key to SSH agent](screenshots/7-1-add-existing-private-key-to-the-agent.png)

![Connect to bastion host](screenshots/7-2-connect-to-the-bastion.png)

![Check stress-ng installation](screenshots/7-3-check-stress-ng-installation.png)

![Check second private instance](screenshots/7-4-check-the-second-private-instance.png)

![Check CPU resources](screenshots/7-5-check-cpu-resources.png)

![Connect to first private instance](screenshots/7-6-connect-to-the-first-private-instance.png)

![Start controlled CPU load on first instance](screenshots/7-7-start-controlled-cpu-load-on-the-first-instance.png)

![Start CPU load on second instance](screenshots/7-8-start-cpu-load-on-the-second-instance.png)

![Monitor Auto Scaling](screenshots/7-9-monitor-auto-scaling.png)

![Check Auto Scaling activity](screenshots/7-10-check-auto-scaling-activity.png)

![Verify current instances](screenshots/7-11-verify-the-current-instances.png)

![Verify ALB target health](screenshots/7-12-verify-alb-target-health.png)

![Test ALB with replacement instances](screenshots/7-13-test-the-alb-with-the-replacement-instances.png)

---

## 7. AWS Console Verification

After deployment, we verified the resources through the AWS Console.

This is important because a successful Terraform apply alone does not prove that the application architecture behaves as expected.

We inspected the following resources.

### 7.1 VPC and Networking

We checked:
- VPC CIDR.
- Public and private subnets.
- Internet Gateway.
- NAT Gateway.
- Route tables.
- Security groups.
- Network ACL.

**Screenshots**

![VPC verification](screenshots/8-1-gui-aws-vpc.png)

![Subnet verification](screenshots/8-1-gui-aws-subnet.png)

![Route table verification](screenshots/8-1-gui-aws-rtb.png)

![Internet Gateway verification](screenshots/8-1-gui-aws-igw.png)

![NAT Gateway verification](screenshots/8-1-gui-aws-nat.png)

![Security group verification](screenshots/8-1-gui-aws-sg.png)

![Network ACL verification](screenshots/8-1-gui-aws-nacl.png)

![EC2 key pair verification](screenshots/8-1-gui-aws-keypair.png)

### 7.2 EC2 Instances

We checked the EC2 instances deployed in the Oregon region.

![EC2 instances](screenshots/9-1-gui-instances-ec2-us-west-2.png)

### 7.3 Target Groups and Load Balancers

We inspected the target group and load balancer configuration.

![Target group](screenshots/13-1-target-groups.png)

![Load balancer](screenshots/14-1-load-balancers.png)

![Historical ALB DNS URL](screenshots/14-2-load-balancers-dns-url.png)

The DNS screenshot is historical evidence from the deployment. The endpoint is no longer active.

### 7.4 S3 Remote State

We verified the S3 bucket and Terraform state object.

![S3 bucket](screenshots/12-1-s3-buckets.png)

![Terraform state object in S3](screenshots/12-2-aws-vpc-alb-asg-terraform-terraform-tfstate-object-in-s3-bucket-vpc-alb-asg-tfstate-1795857797-26538-s3.png)

The S3 bucket was retained after infrastructure cleanup.

---

## 8. Application Load Balancer Testing

### What are we testing?

We want to confirm that:
- The ALB receives HTTP requests.
- The target group contains healthy application instances.
- Requests reach the application instances.
- Both instances can serve application traffic.

### How did we test it?

During the original deployment, we accessed the ALB using its DNS endpoint.

We tested the HTTP response:

```bash
curl -I http://YOUR_ALB_DNS_NAME
```

We also sent repeated requests:

```bash
for i in {1..10}; do
  curl -s http://YOUR_ALB_DNS_NAME
  echo
done
```

### Observed result

The repeated requests were served by two application instances.

| Application instance | Requests served |
|---|---:|
| `ip-10-0-12-187` | 6 |
| `ip-10-0-11-167` | 4 |
| **Total** | **10** |

This confirms that both application instances served requests through the ALB.

It does not establish strict round-robin behavior. Request distribution can vary depending on load balancing behavior and connection handling.

**Screenshots**

![Verify target group health](screenshots/6-10-verify-target-group-health.png)

![Verify load balancing](screenshots/6-12-verify-load-balancing.png)

![Test ALB with replacement instances](screenshots/7-13-test-the-alb-with-the-replacement-instances.png)

---

## 9. Auto Scaling and CPU Load Testing

### What are we testing?

We want to understand two different Auto Scaling behaviors:

1. **Health-based replacement:** An unhealthy instance is replaced.
2. **Metric-based scaling:** The ASG adjusts capacity based on its scaling policy and metric behavior.

These are not the same operation.

### 9.1 Auto Scaling Configuration

The original configuration used:

| Setting | Value |
|---|---:|
| Minimum capacity | 2 |
| Desired capacity | 2 |
| Maximum capacity | 4 |
| CPU target | 50% |
| Instance warmup | 180 seconds |

### 9.2 CPU Load Generation

We used `stress-ng` to generate CPU load on the application instances.

Example command:

```bash
stress-ng --cpu 1 --cpu-load 70 --timeout 5m
```

We then reviewed CloudWatch metrics and the Auto Scaling Group activity history.

### 9.3 What Did We Observe?

The Auto Scaling activity history showed:

- The initial desired capacity changed from 0 to 2.
- Two application instances were launched.
- One instance was taken out of service because of an ELB system health check failure.
- The Auto Scaling Group launched a replacement instance.
- The recorded activities completed successfully.

The replacement instance launch was health-based replacement, not evidence of CPU-based scaling.

### 9.4 Important Learning

A CPU target tracking policy being configured does not guarantee that a scaling event will occur during every test.

To confirm CPU-based scaling, we need to verify:
- The relevant metric over the evaluation period.
- The target tracking alarms.
- The ASG activity history.
- Any scaling cooldown or warmup behavior.
- The actual desired capacity change.

**Observed result:** The project successfully demonstrated Auto Scaling Group management and unhealthy instance replacement. A CPU-triggered scale-out or scale-in event was not confirmed in the recorded activity history.

**Screenshots**

![Monitor Auto Scaling](screenshots/7-9-monitor-auto-scaling.png)

![Review Auto Scaling activity](screenshots/7-10-check-auto-scaling-activity.png)

![Verify current instances](screenshots/7-11-verify-the-current-instances.png)

![Verify ALB target health](screenshots/7-12-verify-alb-target-health.png)

---

## 10. CloudWatch Monitoring

### What are we monitoring?

We used Amazon CloudWatch to inspect Auto Scaling Group average CPU utilization and target tracking alarms.

### Why do we need CloudWatch?

CloudWatch provides visibility into AWS resource metrics.

For Auto Scaling, metrics and alarms help the scaling policy determine when capacity should change.

### What did we configure?

The Terraform configuration created a CloudWatch dashboard for the Auto Scaling Group average CPU metric.

We also reviewed the target tracking alarms managed by the Auto Scaling policy.

### Observations

During the recorded inspection:

- The ASG average CPU graph showed a peak of approximately 4.32% in the selected six-hour period.
- The target tracking high-side alarm was in the `OK` state at the time of inspection.
- The low-side alarm was in the `In alarm` state at the time of inspection.
- These alarm states were observations at that time, not proof of a CPU scaling event during the earlier stress test.

Target tracking uses managed alarm behavior and dynamic thresholds. We should not assume that the target value of 50% is the exact threshold of every underlying alarm.

### Screenshots

![CloudWatch dashboard](screenshots/10-1-cloudwatch-us-west-2.png)

![CloudWatch alarms](screenshots/10-2-cloudwatch-alarms.png)

![Verify high CPU target tracking alarm](screenshots/10-3-targettracking-vpc-alb-asg-lab-asg-alarm-verify-the-high-cpu-alarm.png)

![Find the target tracking alarm](screenshots/11-1-find-the-alarm.png)

![Auto Scaling Groups](screenshots/11-2-auto-scaling-groups.png)

![Auto Scaling Group CLI and Console verification](screenshots/11-3-gui-cli-auto-scaling-groups.png)

![CPU graph with custom time range](screenshots/11-4-graph-after-applying-the-custom-time-range.png)

---

## 11. Troubleshooting and Lessons Learned

Troubleshooting was an important part of this project.

The following table summarizes the issues and concepts we learned while implementing and verifying the infrastructure.

| Area | Observation or issue | Learning |
|---|---|---|
| AWS credentials | Initial Terraform request returned `InvalidClientTokenId` | Verify the active AWS profile and credentials before running Terraform |
| Terraform configuration | Validation identified unsupported target tracking arguments | Check provider resource documentation and supported arguments |
| IAM permissions | Some AWS CLI commands returned AccessDenied | The calling IAM identity needs permission for the requested API action |
| SSM inspection | CLI inspection failed due to missing `ssm:DescribeInstanceInformation` permission | A caller permission failure does not prove the instance-side SSM configuration is broken |
| CloudTrail | Event lookup failed due to missing `cloudtrail:LookupEvents` permission | AccessDenied does not prove that no CloudTrail events exist |
| Target group | An application instance failed an ELB system health check | Verify application availability, health check settings, and target status |
| Auto Scaling | An unhealthy instance was replaced | Health-based replacement is separate from metric-based scaling |
| CPU testing | CPU load was generated, but CPU-triggered scaling was not confirmed | Always verify metrics and activity history instead of assuming scaling occurred |
| Terraform state | State was stored remotely in S3 | Secure remote state and use locking for coordinated operations |

### 11.1 Terraform Validation

We used:

```bash
terraform validate
```

This helped verify that the Terraform configuration was structurally valid.

### 11.2 AWS Identity Verification

When AWS API calls fail, check the active identity:

```bash
aws sts get-caller-identity \
  --profile vpc-alb-asg-lab \
  --region us-west-2
```

Also verify the intended AWS profile and region.

### 11.3 Target Group Health

When a target becomes unhealthy, inspect:
- The target group's health status.
- Health check path and port.
- NGINX service status.
- Application security group rules.
- Network connectivity.
- Instance system status.

For an intentionally recreated lab, an application instance can be checked using:

```bash
sudo systemctl status nginx
```

### 11.4 Terraform State

To inspect Terraform-managed resources:

```bash
terraform state list
```

To inspect outputs:

```bash
terraform output
```

To inspect the S3 backend, use the AWS Console or an authorized AWS CLI identity.

### 11.5 Key Learning

One of the most important lessons from this project is:

**A successful deployment command does not automatically prove that the architecture is working correctly.**

We must verify the network, security rules, application response, target health, Auto Scaling activity, monitoring metrics, and Terraform state.

---

## 12. Infrastructure Cleanup

### Why is cleanup important?

AWS resources can continue to incur charges even after we finish testing.

Examples include:
- NAT Gateway.
- Elastic IP.
- Application Load Balancer.
- EC2 instances.
- EBS volumes.
- Other provisioned services.

After completing the lab, we reviewed the Terraform-managed resources and prepared the destroy operation.

### 12.1 Review Terraform-Managed Resources

```bash
terraform state list
```

### 12.2 Review the Destroy Plan

The following command documents the original cleanup workflow:

```bash
terraform plan -destroy
```

Review the resources carefully before deleting infrastructure.

### 12.3 Historical Cleanup Command

The original cleanup used:

```bash
terraform destroy
```

**Important:** The infrastructure has already been destroyed. Do not execute this command unless you intentionally recreate the environment and understand which resources Terraform currently manages.

### 12.4 Cleanup Verification

After cleanup, we checked:

```bash
terraform state list
```

The state list was empty.

The AWS Console was also inspected to verify that the Auto Scaling Group and VPC infrastructure had been removed.

### 12.5 S3 Backend Retention

The S3 remote state bucket was retained separately after the infrastructure cleanup.

The bucket used by the project was:

```text
vpc-alb-asg-tfstate-1795857797-26538
```

Its state key was:

```text
aws-vpc-alb-asg-terraform/terraform.tfstate
```

The bucket is not the same as the application infrastructure and was not removed by the completed Terraform cleanup.

If the bucket is no longer required, review its contents, versions, access controls, and dependencies before deleting it. Do not remove it while another Terraform configuration still depends on it.

### Screenshots

![Terraform resources managed](screenshots/7-14-resources-terraform-manages.png)

![Review destroy plan](screenshots/7-15-review-the-destroy-plan.png)

![Destroy infrastructure and verify Terraform state](screenshots/7-16-destroy-the-lab-infrastructure-and-verify-terraform-state.png)

![Verify Auto Scaling Group and VPC removal](screenshots/7-17-auto-scaling-group-and-vpc-have-been-removed-from-aws.png)

![Verify retained S3 bucket](screenshots/12-1-s3-buckets.png)

![Verify retained S3 state object](screenshots/12-2-aws-vpc-alb-asg-terraform-terraform-tfstate-object-in-s3-bucket-vpc-alb-asg-tfstate-1795857797-26538-s3.png)

---

## 13. Conclusion

Through this project, we built and verified a multi-AZ AWS infrastructure using Terraform.

We learned how to combine VPC networking, public and private subnets, Internet Gateway, NAT Gateway, security groups, bastion access, an Application Load Balancer, private EC2 instances, an Auto Scaling Group, CPU target tracking, CloudWatch monitoring, and S3 remote state management.

We also learned an important distinction between health-based instance replacement and metric-based scaling. Although the CPU target tracking policy was configured and CPU load was generated, the recorded activity history confirmed unhealthy instance replacement rather than a CPU-triggered scaling event.

Most importantly, we followed the complete infrastructure lifecycle:

**Plan → Provision → Verify → Test → Monitor → Troubleshoot → Clean Up**

This project strengthened my practical understanding of AWS infrastructure, Terraform, networking, security, monitoring, and operational troubleshooting.

---

## 14. Challenge Questions and Learning Review

These questions and answers summarize the concepts covered in this project. They can also be used for interview preparation and technical revision.

### 14.1 Networking Fundamentals

**1. Why do we need a VPC?**

A Virtual Private Cloud (VPC) provides an isolated virtual network in AWS where we can launch and manage resources such as EC2 instances and load balancers.

We can define its IP address range, subnets, route tables, gateways, and security controls.

**In our project:** We created a VPC with CIDR `10.0.0.0/16`.

**2. What is the difference between public and private subnets?**

A public subnet has a route to an Internet Gateway. Resources with suitable public addressing and security rules can communicate with the internet.

A private subnet does not have a direct route to the Internet Gateway. It is generally used for internal application resources.

**In our project:** The ALB and bastion host were deployed in public subnets. Application instances were deployed in private subnets.

**3. Why do we need an Internet Gateway?**

An Internet Gateway enables communication between a VPC and the internet.

For a public subnet to use it, the route table needs an appropriate route to the Internet Gateway.

**In our project:** We attached an Internet Gateway to the VPC and configured public subnet routing.

**4. Why does a private subnet need a NAT Gateway for outbound internet access?**

Private instances may need to download packages, updates, and dependencies.

A NAT Gateway allows private instances to initiate outbound internet connections without assigning them public IP addresses.

**In our project:** We created one shared NAT Gateway and configured private route tables to use it.

**5. Why should application instances be placed in private subnets?**

Private subnets reduce direct exposure of application instances to internet-originated traffic.

They allow the ALB to act as the public entry point while application access is restricted through security groups.

**In our project:** Application instances had no public IP addresses and accepted HTTP traffic from the ALB security group.

### 14.2 Secure Access and Load Balancing

**6. How can we access a private EC2 instance without assigning it a public IP?**

We can use a bastion host or AWS Systems Manager Session Manager when the required configuration, connectivity, and permissions are available.

With a bastion host, we first connect to the bastion and then SSH to the private instance using its private IP address.

**In our project:** We used a bastion host and SSH agent forwarding to access the private instances.

**7. What is the purpose of a bastion host?**

A bastion host is a controlled entry point for administering resources in a private network.

It avoids exposing SSH directly on every private application instance.

**In our project:** SSH access to the bastion was restricted to the administrator's public IP using a `/32` CIDR.

**8. How does an Application Load Balancer distribute requests?**

An Application Load Balancer operates at Layer 7 of the OSI model. It receives application-level traffic and forwards requests to registered targets according to its listener rules and target group configuration.

It considers target health when routing traffic.

**In our project:** The ALB listened on HTTP port 80 and forwarded requests to the application target group.

**9. What is a target group?**

A target group is a logical collection of registered targets that receive traffic from a load balancer.

It defines the target type, protocol, port, and health check configuration.

**In our project:** The target group used EC2 instances on HTTP port 80.

**10. How does an ALB health check identify an unhealthy application instance?**

The ALB periodically sends health check requests to registered targets.

It evaluates the response using the configured protocol, port, path, timeout, and success-code matcher.

If a target repeatedly fails the configured health checks, it can be marked unhealthy.

**In our project:** We used HTTP port 80, path `/`, and expected status code `200`.

### 14.3 Auto Scaling and Monitoring

**11. What is the difference between an Auto Scaling Group and a Launch Template?**

A Launch Template defines how an EC2 instance should be launched, including its AMI, instance type, storage, security groups, IAM profile, and user data.

An Auto Scaling Group manages the number of instances launched using the Launch Template.

**In our project:** The Launch Template defined the Ubuntu application instance configuration. The ASG maintained a minimum of 2, desired capacity of 2, and maximum of 4 instances.

**12. What is target tracking scaling?**

Target tracking scaling attempts to maintain a selected metric around a configured target value.

For example, we can configure an ASG to target average CPU utilization of 50%.

When the metric behavior satisfies the scaling policy, the ASG can add or remove instances, subject to its capacity limits and scaling safeguards.

**In our project:** We configured a 50% CPU target and a 180-second instance warmup.

The recorded activity history confirmed unhealthy instance replacement, but did not establish a CPU-triggered scale-out or scale-in event.

**13. Why do we use CloudWatch?**

Amazon CloudWatch provides monitoring through metrics, dashboards, alarms, and logs.

It helps us understand resource behavior and provides metrics used by Auto Scaling policies.

**In our project:** We created a CloudWatch dashboard for Auto Scaling Group average CPU utilization and inspected the target tracking alarms.

### 14.4 Terraform State and Security

**14. Why should Terraform state be stored remotely?**

Terraform state maps resources in the Terraform configuration to actual infrastructure.

Remote state helps teams share a common state location and coordinate infrastructure operations.

**In our project:** We used an S3 backend to store Terraform state.

**15. What is the purpose of S3 native state locking?**

When multiple Terraform processes attempt to modify the same state, locking helps prevent conflicting operations.

S3 native state locking uses a lock file to coordinate access.

**In our project:** We configured:

```hcl
use_lockfile = true
```

We did not use DynamoDB for state locking.

**16. Why should Terraform state files and credentials not be committed to GitHub?**

Terraform state may contain sensitive infrastructure attributes. Credentials and private keys can provide access to cloud resources.

Committing them to GitHub can expose the environment to unauthorized access.

We should:
- Exclude Terraform state files from Git.
- Exclude sensitive local variable files.
- Never commit AWS credentials.
- Never commit private SSH keys.
- Use secure credential-management mechanisms.
- Protect remote state using appropriate access controls and encryption.

**In our project:** We used `.gitignore` to exclude Terraform state, local variable files, private keys, and generated files.

### 14.5 Overall Learning Outcome

By completing this project, I gained practical experience with:

- Understanding VPC networking and CIDR addressing.
- Creating public and private subnets across two Availability Zones.
- Configuring Internet Gateway, NAT Gateway, and route tables.
- Implementing security group rules for different infrastructure layers.
- Deploying and accessing private EC2 instances through a bastion host.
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
[https://github.com/withmalathi/aws-vpc-alb-asg-terraform](https://github.com/withmalathi/aws-vpc-alb-asg-terraform)

The repository contains:
- Terraform configuration files.
- Project README.
- Screenshot evidence.
- Infrastructure implementation details.
- Verification and cleanup documentation.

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

## 17. Disclaimer

This repository is intended for educational and demonstration purposes.

The infrastructure was deployed in AWS, tested, and subsequently destroyed. The screenshots represent the original deployment and verification activities.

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
