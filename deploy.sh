#!/bin/bash
set -e

# ============================================================
# deploy.sh — Banking Containers Lab — Full AWS Deployment
# Author: Shashank Bukshetwar
# Description: ECS Fargate + ALB + VPC + ECR + SpringBoot
# ============================================================

# ─────────────────────────────────────────
# COLORS
# ─────────────────────────────────────────
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
BLUE='\033[0;34m'
NC='\033[0m'

log()     { echo -e "${GREEN}✅ $1${NC}"; }
warn()    { echo -e "${YELLOW}⚠️  $1${NC}"; }
error()   { echo -e "${RED}❌ $1${NC}"; exit 1; }
section() { echo -e "\n${BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"; echo -e "${BLUE}  $1${NC}"; echo -e "${BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"; }

# ─────────────────────────────────────────
# STEP 0: CONFIG
# ─────────────────────────────────────────
section "STEP 0: Configuration"

export AWS_REGION="ap-south-1"
export AWS_ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
export PROJECT="banking-containers"

log "Account: $AWS_ACCOUNT_ID"
log "Region:  $AWS_REGION"
log "Project: $PROJECT"

# ─────────────────────────────────────────
# STEP 1: VPC
# ─────────────────────────────────────────
section "STEP 1: VPC"

VPC_ID=$(aws ec2 create-vpc \
  --cidr-block 10.0.0.0/16 \
  --tag-specifications "ResourceType=vpc,Tags=[{Key=Name,Value=${PROJECT}-vpc}]" \
  --query 'Vpc.VpcId' --output text)
log "VPC: $VPC_ID"

aws ec2 modify-vpc-attribute --vpc-id $VPC_ID --enable-dns-hostnames
log "DNS Hostnames enabled"

# ─────────────────────────────────────────
# STEP 2: INTERNET GATEWAY
# ─────────────────────────────────────────
section "STEP 2: Internet Gateway"

IGW_ID=$(aws ec2 create-internet-gateway \
  --tag-specifications "ResourceType=internet-gateway,Tags=[{Key=Name,Value=${PROJECT}-igw}]" \
  --query 'InternetGateway.InternetGatewayId' --output text)
aws ec2 attach-internet-gateway --vpc-id $VPC_ID --internet-gateway-id $IGW_ID
log "IGW: $IGW_ID"

# ─────────────────────────────────────────
# STEP 3: SUBNETS
# ─────────────────────────────────────────
section "STEP 3: Subnets"

PUBLIC_SUBNET_1=$(aws ec2 create-subnet \
  --vpc-id $VPC_ID --cidr-block 10.0.1.0/24 \
  --availability-zone ${AWS_REGION}a \
  --tag-specifications "ResourceType=subnet,Tags=[{Key=Name,Value=${PROJECT}-public-1}]" \
  --query 'Subnet.SubnetId' --output text)
log "Public Subnet 1 (1a): $PUBLIC_SUBNET_1"

PUBLIC_SUBNET_2=$(aws ec2 create-subnet \
  --vpc-id $VPC_ID --cidr-block 10.0.2.0/24 \
  --availability-zone ${AWS_REGION}b \
  --tag-specifications "ResourceType=subnet,Tags=[{Key=Name,Value=${PROJECT}-public-2}]" \
  --query 'Subnet.SubnetId' --output text)
log "Public Subnet 2 (1b): $PUBLIC_SUBNET_2"

PRIVATE_SUBNET_1=$(aws ec2 create-subnet \
  --vpc-id $VPC_ID --cidr-block 10.0.3.0/24 \
  --availability-zone ${AWS_REGION}a \
  --tag-specifications "ResourceType=subnet,Tags=[{Key=Name,Value=${PROJECT}-private-1}]" \
  --query 'Subnet.SubnetId' --output text)
log "Private Subnet 1 (1a): $PRIVATE_SUBNET_1"

PRIVATE_SUBNET_2=$(aws ec2 create-subnet \
  --vpc-id $VPC_ID --cidr-block 10.0.4.0/24 \
  --availability-zone ${AWS_REGION}b \
  --tag-specifications "ResourceType=subnet,Tags=[{Key=Name,Value=${PROJECT}-private-2}]" \
  --query 'Subnet.SubnetId' --output text)
log "Private Subnet 2 (1b): $PRIVATE_SUBNET_2"

# ─────────────────────────────────────────
# STEP 4: ROUTE TABLES
# ─────────────────────────────────────────
section "STEP 4: Route Tables"

# Public RT
PUBLIC_RT=$(aws ec2 create-route-table \
  --vpc-id $VPC_ID \
  --tag-specifications "ResourceType=route-table,Tags=[{Key=Name,Value=${PROJECT}-public-rt}]" \
  --query 'RouteTable.RouteTableId' --output text)
aws ec2 create-route --route-table-id $PUBLIC_RT --destination-cidr-block 0.0.0.0/0 --gateway-id $IGW_ID
aws ec2 associate-route-table --subnet-id $PUBLIC_SUBNET_1 --route-table-id $PUBLIC_RT
aws ec2 associate-route-table --subnet-id $PUBLIC_SUBNET_2 --route-table-id $PUBLIC_RT
log "Public Route Table: $PUBLIC_RT"

# NAT Gateway
EIP_ALLOC=$(aws ec2 allocate-address --domain vpc --query 'AllocationId' --output text)
NAT_GW=$(aws ec2 create-nat-gateway \
  --subnet-id $PUBLIC_SUBNET_1 \
  --allocation-id $EIP_ALLOC \
  --tag-specifications "ResourceType=natgateway,Tags=[{Key=Name,Value=${PROJECT}-nat}]" \
  --query 'NatGateway.NatGatewayId' --output text)
warn "NAT Gateway creating: $NAT_GW (2-3 min)..."
aws ec2 wait nat-gateway-available --nat-gateway-ids $NAT_GW
log "NAT Gateway ready: $NAT_GW"

# Private RT
PRIVATE_RT=$(aws ec2 create-route-table \
  --vpc-id $VPC_ID \
  --tag-specifications "ResourceType=route-table,Tags=[{Key=Name,Value=${PROJECT}-private-rt}]" \
  --query 'RouteTable.RouteTableId' --output text)
aws ec2 create-route --route-table-id $PRIVATE_RT --destination-cidr-block 0.0.0.0/0 --nat-gateway-id $NAT_GW
aws ec2 associate-route-table --subnet-id $PRIVATE_SUBNET_1 --route-table-id $PRIVATE_RT
aws ec2 associate-route-table --subnet-id $PRIVATE_SUBNET_2 --route-table-id $PRIVATE_RT
log "Private Route Table: $PRIVATE_RT"

# ─────────────────────────────────────────
# STEP 5: SECURITY GROUPS
# ─────────────────────────────────────────
section "STEP 5: Security Groups"

ALB_SG=$(aws ec2 create-security-group \
  --group-name "${PROJECT}-alb-sg" \
  --description "ALB SG - allows inbound HTTP from internet" \
  --vpc-id $VPC_ID --query 'GroupId' --output text)
aws ec2 authorize-security-group-ingress \
  --group-id $ALB_SG --protocol tcp --port 80 --cidr 0.0.0.0/0
log "ALB SG: $ALB_SG"

ECS_SG=$(aws ec2 create-security-group \
  --group-name "${PROJECT}-ecs-sg" \
  --description "ECS SG - only ALB can reach tasks on 8080" \
  --vpc-id $VPC_ID --query 'GroupId' --output text)
aws ec2 authorize-security-group-ingress \
  --group-id $ECS_SG --protocol tcp --port 8080 --source-group $ALB_SG
log "ECS SG: $ECS_SG"

# ─────────────────────────────────────────
# STEP 6: ECR + DOCKER BUILD + PUSH
# ─────────────────────────────────────────
section "STEP 6: ECR + Docker Build"

# Create ECR repo if not exists
aws ecr describe-repositories --repository-names ${PROJECT}-app --region $AWS_REGION 2>/dev/null || \
  aws ecr create-repository --repository-name ${PROJECT}-app --region $AWS_REGION
ECR_URI="${AWS_ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com/${PROJECT}-app"
log "ECR URI: $ECR_URI"

# Maven build
warn "Building SpringBoot JAR..."
cd "$(dirname "$0")"
mvn clean package -DskipTests -q
log "JAR built!"

# Docker build + push
warn "Building AMD64 Docker image..."
aws ecr get-login-password --region $AWS_REGION | \
  docker login --username AWS --password-stdin $AWS_ACCOUNT_ID.dkr.ecr.$AWS_REGION.amazonaws.com

docker buildx create --name multibuilder --use 2>/dev/null || docker buildx use multibuilder
docker buildx build \
  --platform linux/amd64 \
  --tag ${ECR_URI}:latest \
  --push \
  --provenance=false \
  .
log "Image pushed to ECR!"

# ─────────────────────────────────────────
# STEP 7: IAM ROLE
# ─────────────────────────────────────────
section "STEP 7: IAM Task Execution Role"

cat > /tmp/ecs-trust-policy.json << 'TRUSTEOF'
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Principal": { "Service": "ecs-tasks.amazonaws.com" },
    "Action": "sts:AssumeRole"
  }]
}
TRUSTEOF

TASK_EXEC_ROLE_ARN=$(aws iam create-role \
  --role-name ${PROJECT}-task-execution-role \
  --assume-role-policy-document file:///tmp/ecs-trust-policy.json \
  --query 'Role.Arn' --output text 2>/dev/null || \
  aws iam get-role --role-name ${PROJECT}-task-execution-role \
  --query 'Role.Arn' --output text)

aws iam attach-role-policy \
  --role-name ${PROJECT}-task-execution-role \
  --policy-arn arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy 2>/dev/null || true
log "Task Execution Role: $TASK_EXEC_ROLE_ARN"

# ─────────────────────────────────────────
# STEP 8: ECS CLUSTER + TASK DEFINITION
# ─────────────────────────────────────────
section "STEP 8: ECS Cluster + Task Definition"

# Service linked role
aws iam create-service-linked-role --aws-service-name ecs.amazonaws.com 2>/dev/null || true

CLUSTER_ARN=$(aws ecs create-cluster \
  --cluster-name ${PROJECT}-cluster \
  --capacity-providers FARGATE \
  --region $AWS_REGION \
  --query 'cluster.clusterArn' --output text)
log "ECS Cluster: $CLUSTER_ARN"

# CloudWatch Log Group
aws logs create-log-group --log-group-name /ecs/${PROJECT} --region $AWS_REGION 2>/dev/null || true
log "CloudWatch Log Group: /ecs/${PROJECT}"

# Task Definition
cat > /tmp/task-definition.json << EOF
{
  "family": "${PROJECT}-task",
  "networkMode": "awsvpc",
  "requiresCompatibilities": ["FARGATE"],
  "cpu": "256",
  "memory": "512",
  "executionRoleArn": "${TASK_EXEC_ROLE_ARN}",
  "containerDefinitions": [{
    "name": "banking-app",
    "image": "${ECR_URI}:latest",
    "portMappings": [{"containerPort": 8080, "protocol": "tcp"}],
    "essential": true,
    "logConfiguration": {
      "logDriver": "awslogs",
      "options": {
        "awslogs-group": "/ecs/${PROJECT}",
        "awslogs-region": "${AWS_REGION}",
        "awslogs-stream-prefix": "banking-app"
      }
    },
    "healthCheck": {
      "command": ["CMD-SHELL", "curl -f http://localhost:8080/health || exit 1"],
      "interval": 30,
      "timeout": 5,
      "retries": 3,
      "startPeriod": 60
    }
  }]
}
EOF

TASK_DEF_ARN=$(aws ecs register-task-definition \
  --cli-input-json file:///tmp/task-definition.json \
  --region $AWS_REGION \
  --query 'taskDefinition.taskDefinitionArn' --output text)
log "Task Definition: $TASK_DEF_ARN"

# ─────────────────────────────────────────
# STEP 9: ALB + TARGET GROUP + LISTENER
# ─────────────────────────────────────────
section "STEP 9: ALB + Target Group + Listener"

ALB_ARN=$(aws elbv2 create-load-balancer \
  --name ${PROJECT}-alb \
  --subnets $PUBLIC_SUBNET_1 $PUBLIC_SUBNET_2 \
  --security-groups $ALB_SG \
  --scheme internet-facing \
  --type application \
  --region $AWS_REGION \
  --query 'LoadBalancers[0].LoadBalancerArn' --output text)
log "ALB: $ALB_ARN"

ALB_DNS=$(aws elbv2 describe-load-balancers \
  --load-balancer-arns $ALB_ARN \
  --query 'LoadBalancers[0].DNSName' --output text)
log "ALB DNS: $ALB_DNS"

TG_ARN=$(aws elbv2 create-target-group \
  --name ${PROJECT}-tg-8080 \
  --protocol HTTP --port 8080 \
  --vpc-id $VPC_ID \
  --target-type ip \
  --health-check-path /health \
  --health-check-port 8080 \
  --health-check-interval-seconds 30 \
  --health-check-timeout-seconds 5 \
  --healthy-threshold-count 2 \
  --unhealthy-threshold-count 3 \
  --region $AWS_REGION \
  --query 'TargetGroups[0].TargetGroupArn' --output text)
log "Target Group: $TG_ARN"

aws elbv2 create-listener \
  --load-balancer-arn $ALB_ARN \
  --protocol HTTP --port 80 \
  --default-actions Type=forward,TargetGroupArn=$TG_ARN \
  --region $AWS_REGION > /dev/null
log "Listener created!"

# ─────────────────────────────────────────
# STEP 10: ECS SERVICE
# ─────────────────────────────────────────
section "STEP 10: ECS Service"

aws ecs create-service \
  --cluster ${PROJECT}-cluster \
  --service-name ${PROJECT}-service \
  --task-definition ${PROJECT}-task \
  --desired-count 2 \
  --launch-type FARGATE \
  --network-configuration "awsvpcConfiguration={subnets=[${PRIVATE_SUBNET_1},${PRIVATE_SUBNET_2}],securityGroups=[${ECS_SG}],assignPublicIp=DISABLED}" \
  --load-balancers "targetGroupArn=${TG_ARN},containerName=banking-app,containerPort=8080" \
  --health-check-grace-period-seconds 60 \
  --region $AWS_REGION > /dev/null
log "ECS Service created!"

# ─────────────────────────────────────────
# DONE
# ─────────────────────────────────────────
section "DEPLOYMENT COMPLETE!"
echo ""
echo -e "${GREEN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo -e "${GREEN}  App URL: http://${ALB_DNS}${NC}"
echo -e "${GREEN}  Health:  http://${ALB_DNS}/health${NC}"
echo -e "${GREEN}  Accounts: http://${ALB_DNS}/api/accounts${NC}"
echo -e "${GREEN}  Transactions: http://${ALB_DNS}/api/transactions${NC}"
echo -e "${GREEN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
warn "Tasks start hone mein 3-4 min lagte hain!"
warn "Cleanup ke liye: ./scripts/cleanup.sh"
