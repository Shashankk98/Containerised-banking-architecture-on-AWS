#!/bin/bash

# ============================================================
# cleanup.sh — Banking Containers Lab — AWS Cleanup
# Author: Shashank Bukshetwar
# Description: Sab AWS resources delete karo — billing stop!
# ============================================================

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
BLUE='\033[0;34m'
NC='\033[0m'

log()     { echo -e "${GREEN}✅ $1${NC}"; }
warn()    { echo -e "${YELLOW}⚠️  $1${NC}"; }
error()   { echo -e "${RED}❌ $1${NC}"; }
section() { echo -e "\n${BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"; echo -e "${BLUE}  $1${NC}"; echo -e "${BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"; }

export AWS_REGION="ap-south-1"
export AWS_ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
export PROJECT="banking-containers"

section "CLEANUP: $PROJECT — ap-south-1"
warn "Yeh sab AWS resources delete karega!"
echo ""
read -p "Confirm? (yes/no): " CONFIRM
[[ "$CONFIRM" != "yes" ]] && echo "Cancelled." && exit 0

# ─────────────────────────────────────────
# 1. ECS SERVICE (pehle stop karo)
# ─────────────────────────────────────────
section "1. ECS Service"
aws ecs update-service \
  --cluster ${PROJECT}-cluster \
  --service ${PROJECT}-service \
  --desired-count 0 \
  --region $AWS_REGION > /dev/null 2>&1 && warn "Service scaled to 0"

sleep 10

aws ecs delete-service \
  --cluster ${PROJECT}-cluster \
  --service ${PROJECT}-service \
  --force \
  --region $AWS_REGION > /dev/null 2>&1 && log "ECS Service deleted"

# ─────────────────────────────────────────
# 2. ECS CLUSTER
# ─────────────────────────────────────────
section "2. ECS Cluster"
aws ecs delete-cluster \
  --cluster ${PROJECT}-cluster \
  --region $AWS_REGION > /dev/null 2>&1 && log "ECS Cluster deleted"

# ─────────────────────────────────────────
# 3. ALB + TARGET GROUP + LISTENER
# ─────────────────────────────────────────
section "3. ALB + Target Group"

ALB_ARN=$(aws elbv2 describe-load-balancers \
  --names ${PROJECT}-alb \
  --region $AWS_REGION \
  --query 'LoadBalancers[0].LoadBalancerArn' \
  --output text 2>/dev/null)

if [[ "$ALB_ARN" != "None" && -n "$ALB_ARN" ]]; then
  # Listeners delete
  LISTENERS=$(aws elbv2 describe-listeners \
    --load-balancer-arn $ALB_ARN \
    --region $AWS_REGION \
    --query 'Listeners[*].ListenerArn' \
    --output text 2>/dev/null)
  for L in $LISTENERS; do
    aws elbv2 delete-listener --listener-arn $L --region $AWS_REGION > /dev/null 2>&1
  done
  log "Listeners deleted"

  # ALB delete
  aws elbv2 delete-load-balancer --load-balancer-arn $ALB_ARN --region $AWS_REGION > /dev/null 2>&1
  log "ALB deleted"
  warn "ALB deletion complete hone tak wait (10s)..."
  sleep 10
fi

# Target Groups delete
TG_ARNS=$(aws elbv2 describe-target-groups \
  --region $AWS_REGION \
  --query "TargetGroups[?starts_with(TargetGroupName,'${PROJECT}')].TargetGroupArn" \
  --output text 2>/dev/null)
for TG in $TG_ARNS; do
  aws elbv2 delete-target-group --target-group-arn $TG --region $AWS_REGION > /dev/null 2>&1
  log "Target Group deleted: $TG"
done

# ─────────────────────────────────────────
# 4. NAT GATEWAY (sabse pehle — warna VPC delete nahi hogi)
# ─────────────────────────────────────────
section "4. NAT Gateway + Elastic IP"

NAT_IDS=$(aws ec2 describe-nat-gateways \
  --filter "Name=tag:Name,Values=${PROJECT}-nat" \
            "Name=state,Values=available" \
  --query 'NatGateways[*].NatGatewayId' \
  --output text 2>/dev/null)

for NAT in $NAT_IDS; do
  # Elastic IP dhundo
  EIP_ALLOC=$(aws ec2 describe-nat-gateways \
    --nat-gateway-ids $NAT \
    --query 'NatGateways[0].NatGatewayAddresses[0].AllocationId' \
    --output text 2>/dev/null)

  aws ec2 delete-nat-gateway --nat-gateway-id $NAT > /dev/null 2>&1
  warn "NAT Gateway deleting: $NAT (60s wait)..."
  sleep 60

  # EIP release
  if [[ -n "$EIP_ALLOC" && "$EIP_ALLOC" != "None" ]]; then
    aws ec2 release-address --allocation-id $EIP_ALLOC > /dev/null 2>&1
    log "Elastic IP released: $EIP_ALLOC"
  fi
done

# ─────────────────────────────────────────
# 5. VPC RESOURCES
# ─────────────────────────────────────────
section "5. VPC Resources"

VPC_ID=$(aws ec2 describe-vpcs \
  --filters "Name=tag:Name,Values=${PROJECT}-vpc" \
  --query 'Vpcs[0].VpcId' \
  --output text 2>/dev/null)

if [[ "$VPC_ID" != "None" && -n "$VPC_ID" ]]; then

  # Security Groups
  SG_IDS=$(aws ec2 describe-security-groups \
    --filters "Name=vpc-id,Values=$VPC_ID" \
    --query "SecurityGroups[?GroupName!='default'].GroupId" \
    --output text 2>/dev/null)
  for SG in $SG_IDS; do
    aws ec2 delete-security-group --group-id $SG > /dev/null 2>&1
    log "Security Group deleted: $SG"
  done

  # Subnets
  SUBNET_IDS=$(aws ec2 describe-subnets \
    --filters "Name=vpc-id,Values=$VPC_ID" \
    --query 'Subnets[*].SubnetId' \
    --output text 2>/dev/null)
  for SUBNET in $SUBNET_IDS; do
    aws ec2 delete-subnet --subnet-id $SUBNET > /dev/null 2>&1
    log "Subnet deleted: $SUBNET"
  done

  # Route Tables (non-main)
  RT_IDS=$(aws ec2 describe-route-tables \
    --filters "Name=vpc-id,Values=$VPC_ID" \
    --query 'RouteTables[?Associations[0].Main!=`true`].RouteTableId' \
    --output text 2>/dev/null)
  for RT in $RT_IDS; do
    aws ec2 delete-route-table --route-table-id $RT > /dev/null 2>&1
    log "Route Table deleted: $RT"
  done

  # Internet Gateway
  IGW_IDS=$(aws ec2 describe-internet-gateways \
    --filters "Name=attachment.vpc-id,Values=$VPC_ID" \
    --query 'InternetGateways[*].InternetGatewayId' \
    --output text 2>/dev/null)
  for IGW in $IGW_IDS; do
    aws ec2 detach-internet-gateway --internet-gateway-id $IGW --vpc-id $VPC_ID > /dev/null 2>&1
    aws ec2 delete-internet-gateway --internet-gateway-id $IGW > /dev/null 2>&1
    log "IGW deleted: $IGW"
  done

  # VPC
  aws ec2 delete-vpc --vpc-id $VPC_ID > /dev/null 2>&1
  log "VPC deleted: $VPC_ID"
fi

# ─────────────────────────────────────────
# 6. IAM ROLE
# ─────────────────────────────────────────
section "6. IAM Role"
aws iam detach-role-policy \
  --role-name ${PROJECT}-task-execution-role \
  --policy-arn arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy > /dev/null 2>&1
aws iam delete-role \
  --role-name ${PROJECT}-task-execution-role > /dev/null 2>&1
log "IAM Role deleted"

# ─────────────────────────────────────────
# 7. ECR IMAGES (repo rakhte hain, images delete)
# ─────────────────────────────────────────
section "7. ECR Images"
IMAGE_IDS=$(aws ecr list-images \
  --repository-name ${PROJECT}-app \
  --region $AWS_REGION \
  --query 'imageIds[*]' \
  --output json 2>/dev/null)

if [[ "$IMAGE_IDS" != "[]" && -n "$IMAGE_IDS" ]]; then
  aws ecr batch-delete-image \
    --repository-name ${PROJECT}-app \
    --region $AWS_REGION \
    --image-ids "$IMAGE_IDS" > /dev/null 2>&1
  log "ECR images deleted"
fi

aws ecr delete-repository \
  --repository-name ${PROJECT}-app \
  --region $AWS_REGION \
  --force > /dev/null 2>&1
log "ECR repository deleted"

# ─────────────────────────────────────────
# 8. CLOUDWATCH LOGS
# ─────────────────────────────────────────
section "8. CloudWatch Log Group"
aws logs delete-log-group \
  --log-group-name /ecs/${PROJECT} \
  --region $AWS_REGION > /dev/null 2>&1
log "Log Group deleted"

# ─────────────────────────────────────────
# DONE
# ─────────────────────────────────────────
section "CLEANUP COMPLETE!"
echo -e "${GREEN}Sab kuch delete ho gaya — billing band! 💰${NC}"
echo -e "${YELLOW}Dobara deploy karne ke liye: ./deploy.sh${NC}"
