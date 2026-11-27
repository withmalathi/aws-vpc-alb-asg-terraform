# Target tracking creates and manages the CloudWatch alarms it needs.
# This dashboard gives the lab a visible CPU metric for the ASG.
resource "aws_cloudwatch_dashboard" "asg" {
  dashboard_name = "${var.project_name}-dashboard"

  dashboard_body = jsonencode({
    widgets = [
      {
        type   = "metric"
        x      = 0
        y      = 0
        width  = 12
        height = 6
        properties = {
          title   = "Auto Scaling Group average CPU utilization"
          view    = "timeSeries"
          region  = var.aws_region
          period  = 60
          stat    = "Average"
          metrics = [
            ["AWS/EC2", "CPUUtilization", "AutoScalingGroupName", aws_autoscaling_group.app.name]
          ]
        }
      }
    ]
  })
}
