# Cost-conscious lab design: one NAT Gateway is shared by both private subnets.
# This is not AZ-independent NAT high availability. A production design may use
# one NAT Gateway per AZ, with additional hourly and data-processing cost.
resource "aws_eip" "nat" {
  domain = "vpc"

  tags = {
    Name = "${var.project_name}-nat-eip"
  }

  depends_on = [aws_internet_gateway.main]
}

resource "aws_nat_gateway" "main" {
  allocation_id = aws_eip.nat.id
  subnet_id     = aws_subnet.public[0].id

  tags = {
    Name = "${var.project_name}-nat"
  }

  depends_on = [aws_internet_gateway.main]
}
