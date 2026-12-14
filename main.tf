resource "aws_ecs_cluster" "website" {
  name = "website-cluster"

  configuration {
    execute_command_configuration {
      logging = "DEFAULT"
    }
  }
}

variable "public_subnets" {
  type = list(string)
}

resource "aws_cloudwatch_log_group" "ecs" {
  name = "/ecs/httpd"
}

data "aws_iam_policy_document" "ecs" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ecs-tasks.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "ecs_execution" {
  name               = "ecsTaskExecutionRole"
  assume_role_policy = data.aws_iam_policy_document.ecs.json
}

resource "aws_iam_role_policy_attachment" "ecs_execution" {
  role       = aws_iam_role.ecs_execution.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

resource "aws_ecs_task_definition" "httpd" {
  family                   = "httpd"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = "256"
  memory                   = "512"
  execution_role_arn       = aws_iam_role.ecs_execution.arn

  container_definitions = jsonencode([
    {
      name      = "httpd"
      image     = "392362835507.dkr.ecr.eu-west-2.amazonaws.com/saturday-app:1.1"
      essential = true

      portMappings = [
        {
          containerPort = 80
          hostPort      = 80
        }
      ]

      logConfiguration = {
        logDriver = "awslogs"

        options = {
          awslogs-group         = "/ecs/httpd"
          awslogs-region        = "eu-west-2"
          awslogs-stream-prefix = "ecs"
        }
      }
    }
  ])
}

resource "aws_security_group" "ecs" {
  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_lb" "httpd" {
  name               = "httpd"
  load_balancer_type = "application"
  subnets            = var.public_subnets
  security_groups    = [aws_security_group.ecs.id]
}

resource "aws_lb_target_group" "httpd" {
  name        = "httpd"
  port        = 80
  protocol    = "HTTP"
  target_type = "ip"
  vpc_id      = var.vpc_id

  health_check {
    path = "/"
  }
}

variable "vpc_id" {
  type = string
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.httpd.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.httpd.arn
  }
}

resource "aws_ecs_service" "httpd" {
  name            = "httpd"
  cluster         = aws_ecs_cluster.website.id
  task_definition = aws_ecs_task_definition.httpd.arn
  launch_type     = "FARGATE"
  desired_count   = 1

  network_configuration {
    subnets          = var.public_subnets
    security_groups  = [aws_security_group.ecs.id]
    assign_public_ip = true
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.httpd.arn
    container_name   = "httpd"
    container_port   = 80
  }

  depends_on = [
    aws_lb_listener.http
  ]
}