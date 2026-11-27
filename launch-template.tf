resource "aws_launch_template" "app" {
  name_prefix   = "${var.project_name}-app-"
  image_id      = data.aws_ssm_parameter.ubuntu_ami.value
  instance_type = var.app_instance_type
  key_name      = var.key_pair_name

  vpc_security_group_ids = [aws_security_group.app.id]

  iam_instance_profile {
    name = aws_iam_instance_profile.ec2_ssm.name
  }

  block_device_mappings {
    device_name = "/dev/sda1"

    ebs {
      volume_size           = var.root_volume_size
      volume_type           = "gp3"
      encrypted             = true
      delete_on_termination = true
    }
  }

  metadata_options {
    http_tokens = "required"
  }

  user_data = base64encode(<<-EOF
    #!/bin/bash
    set -euxo pipefail
    apt-get update
    DEBIAN_FRONTEND=noninteractive apt-get install -y nginx stress-ng
    systemctl enable nginx
    cat > /var/www/html/index.html <<'HTML'
    <!doctype html>
    <html>
      <head><title>Terraform Auto Scaling Lab</title></head>
      <body style="font-family:Arial;text-align:center;margin-top:10%">
        <h1>Welcome to the AWS ALB + Auto Scaling Lab</h1>
        <h2>Served by: $(hostname)</h2>
        <p>Deployed using Terraform on Ubuntu 24.04 and NGINX.</p>
      </body>
    </html>
    HTML
    systemctl restart nginx
  EOF
  )

  tag_specifications {
    resource_type = "instance"

    tags = {
      Name = "${var.project_name}-app"
      Role = "application"
    }
  }

  tag_specifications {
    resource_type = "volume"

    tags = {
      Name = "${var.project_name}-app-volume"
    }
  }

  lifecycle {
    create_before_destroy = true
  }
}
