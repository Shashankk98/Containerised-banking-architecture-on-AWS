# 🏦 Banking Containers — AWS ECS Fargate Lab

> **AWS SimuLearn Lab:** Isolation with Containers  
> **Tech Stack:** SpringBoot 3.2 · Java 21 · Docker · AWS ECS Fargate · ALB · ECR · VPC  
> **Author:** Shashank Bukshetwar  
> **Region:** ap-south-1 (Mumbai)

---

## 📋 Table of Contents

- [Architecture Overview](#architecture-overview)
- [AWS Services Used](#aws-services-used)
- [Project Structure](#project-structure)
- [API Endpoints](#api-endpoints)
- [Quick Start](#quick-start)
- [Step-by-Step What Was Built](#step-by-step-what-was-built)
- [Key Concepts & Interview Points](#key-concepts--interview-points)
- [Troubleshooting](#troubleshooting)
- [Cleanup](#cleanup)

---

## 🏗️ Architecture Overview

```
Internet
    │
    ▼
Application Load Balancer (Public Subnet — port 80)
    │         │
    ▼         ▼
ECS Task 1   ECS Task 2       ← Private Subnets (ap-south-1a, 1b)
(SpringBoot) (SpringBoot)     ← Port 8080, Non-root user
    │
    ▼
NAT Gateway → ECR (image pull)
             CloudWatch (logs)

VPC: 10.0.0.0/16
├── Public Subnet 1:  10.0.1.0/24  (ap-south-1a) — ALB + NAT
├── Public Subnet 2:  10.0.2.0/24  (ap-south-1b) — ALB
├── Private Subnet 1: 10.0.3.0/24  (ap-south-1a) — ECS Tasks
└── Private Subnet 2: 10.0.4.0/24  (ap-south-1b) — ECS Tasks
```

---

## ☁️ AWS Services Used

| Service | Purpose | Key Config |
|---|---|---|
| **VPC** | Isolated network boundary | 10.0.0.0/16 |
| **Subnets** | Public (ALB) + Private (ECS) | Multi-AZ — 1a + 1b |
| **IGW** | Internet access for public subnet | Attached to VPC |
| **NAT Gateway** | Outbound internet for private subnet | In public subnet with Elastic IP |
| **Security Groups** | Firewall rules | SG Chaining — ALB-SG → ECS-SG |
| **ECR** | Docker image registry | linux/amd64 image |
| **ECS Fargate** | Serverless container platform | awsvpc network mode |
| **ALB** | Load balancer | internet-facing, port 80 |
| **Target Group** | ECS task routing | port 8080, /health check |
| **IAM** | Task execution permissions | ECR pull + CloudWatch |
| **CloudWatch** | Container logs | /ecs/banking-containers |

---

## 📁 Project Structure

```
banking-app/
├── src/
│   └── main/
│       ├── java/com/banking/
│       │   ├── BankingApplication.java    ← SpringBoot entry point
│       │   └── BankingController.java     ← REST endpoints
│       └── resources/
│           └── application.properties     ← server.port=8080
├── Dockerfile                             ← Multi-stage, non-root, AMD64
├── pom.xml                                ← SpringBoot 3.2.5, Java 21
├── deploy.sh                              ← Full AWS infrastructure deploy
├── cleanup.sh                             ← Full AWS resource cleanup
└── README.md                              ← This file
```

---

## 🔌 API Endpoints

| Method | Endpoint | Description |
|---|---|---|
| GET | `/health` | App health status |
| GET | `/api/accounts` | Mock bank accounts |
| GET | `/api/transactions` | Mock transactions |

**Sample Response — /health:**
```json
{
  "status": "UP",
  "service": "Banking App",
  "version": "1.0.0",
  "environment": "AWS ECS Fargate"
}
```

**Sample Response — /api/accounts:**
```json
[
  { "id": "ACC001", "holder": "Shashank B", "type": "Savings", "balance": 125000.50 },
  { "id": "ACC002", "holder": "John Doe",   "type": "Current", "balance": 500000.00 }
]
```

---

## 🚀 Quick Start

### Prerequisites
```bash
java -version    # Java 21+
mvn -version     # Maven 3.9+
docker --version # Docker 20+
aws --version    # AWS CLI v2
```

### Deploy (Full Infrastructure)
```bash
# 1. Clone the repo
git clone https://github.com/Shashankk98/banking-containers.git
cd banking-containers/banking-app

# 2. Make scripts executable
chmod +x deploy.sh cleanup.sh

# 3. Deploy everything
./deploy.sh

# 4. Test (ALB DNS milega deploy.sh ke output mein)
curl http://<ALB_DNS>/health
curl http://<ALB_DNS>/api/accounts
curl http://<ALB_DNS>/api/transactions
```

### Cleanup (Delete All Resources)
```bash
./cleanup.sh
# "yes" type karo confirm karne ke liye
```

---

## 🔨 Step-by-Step What Was Built

### Step 1 — VPC
```bash
aws ec2 create-vpc --cidr-block 10.0.0.0/16
aws ec2 modify-vpc-attribute --enable-dns-hostnames  # ECS ke liye zaroori
```
**Why:** Isolated network boundary. DNS hostnames ECR endpoint resolve karne ke liye zaroori hai.

---

### Step 2 — Internet Gateway
```bash
aws ec2 create-internet-gateway
aws ec2 attach-internet-gateway --vpc-id $VPC_ID
```
**Why:** Public subnet ko internet se connect karta hai. Sirf attach karna kaafi nahi — Route Table mein entry bhi chahiye.

---

### Step 3 — Subnets (4 total)
```bash
# Public (ALB): 10.0.1.0/24 (1a), 10.0.2.0/24 (1b)
# Private (ECS): 10.0.3.0/24 (1a), 10.0.4.0/24 (1b)
```
**Why:** ALB ko 2 AZ mein rehna mandatory hai (AWS rule). ECS tasks private mein — directly internet se accessible nahi.

---

### Step 4 — Route Tables
```bash
# Public RT: 0.0.0.0/0 → IGW
# Private RT: 0.0.0.0/0 → NAT Gateway
```
**Why:** Route Table = GPS. Public subnet internet se baat kar sakti hai. Private subnet sirf outbound (ECR pull ke liye).

---

### Step 5 — NAT Gateway + Elastic IP
```bash
aws ec2 allocate-address --domain vpc          # Elastic IP
aws ec2 create-nat-gateway --subnet-id PUBLIC  # Public subnet mein!
```
**Why:** Private subnet ke ECS tasks ko ECR se image pull karni hoti hai. NAT one-way — bahar ja sakte ho, andar nahi aa sakte.

---

### Step 6 — Security Groups (SG Chaining)
```bash
# ALB-SG: 0.0.0.0/0 → port 80
# ECS-SG: ALB-SG → port 8080  (IP nahi, SG ID source!)
```
**Why:** SG chaining — ALB ka IP change hone pe bhi rule break nahi hoga. Defense in depth.

---

### Step 7 — ECR + Docker
```bash
docker buildx build --platform linux/amd64  # Mac M-series fix!
docker push <ECR_URI>:latest
```
**Why:** Mac M-series ARM64 build karta hai, ECS AMD64 chahiye. `--platform linux/amd64` explicitly specify karo.

---

### Step 8 — ECS Fargate
```bash
# Task Definition: awsvpc mode, 256 CPU, 512 MB, port 8080
# Service: desired-count=2, FARGATE, private subnets
```
**Why:** `awsvpc` mode — har task ka apna ENI, apna IP, apna SG. Container isolation ka core.

---

### Step 9 — ALB + Target Group
```bash
# ALB: internet-facing, public subnets
# TG: target-type=ip, port 8080, /health check
# Listener: port 80 → TG forward
```
**Why:** `target-type=ip` Fargate ke liye zaroori (awsvpc mode). Health check /health pe — SpringBoot actuator.

---

## 🎤 Key Concepts & Interview Points

### 1. Container Isolation — awsvpc Network Mode
> *"Fargate mein `awsvpc` network mode use kiya — har ECS task ka apna dedicated ENI hota hai, apna private IP, apna security group. Ek task doosre task ka traffic nahi dekh sakta even if same cluster pe hain. Yahi true container isolation hai — banking compliance ke liye must."*

### 2. Public vs Private Subnet
> *"Dono mein fark sirf Route Table ka hai. Public mein `0.0.0.0/0 → IGW` — direct internet access. Private mein `0.0.0.0/0 → NAT` — outbound only. ECS tasks private mein rakhe — koi bhi internet se directly reach nahi kar sakta. ALB public mein hai — woh controlled entry point hai."*

### 3. Security Group Chaining
> *"ECS-SG mein source as IP nahi rakha — ALB ka Security Group ID rakha. ALB scale hone pe nayi instances aati hain naye IPs ke saath, lekin sab ALB-SG se tagged hoti hain. ECS rule automatically allow karega bina kisi change ke."*

### 4. NAT Gateway vs IGW
> *"IGW bidirectional hai — internet se andar bhi aa sakta hai, andar se bahar bhi. NAT unidirectional — sirf private resources bahar ja sakte hain. NAT IP translation karta hai — ECS task ka private IP apne Elastic IP se replace karta hai. Internet ko private IP kabhi nahi dikhta."*

### 5. Multi-platform Docker Build
> *"Mac M-series pe ARM64 images build hoti hain by default. AWS Fargate AMD64 expect karta hai. `docker buildx build --platform linux/amd64` se explicitly AMD64 image build ki aur ECR pe push ki. Production mein architecture mismatch ek common gotcha hai."*

### 6. Non-root Container User
> *"Container mein non-root user `banking` banaya. Linux mein ports below 1024 root privileges chahiye — isliye app 8080 pe chali, 80 pe nahi. ALB port mapping karta hai 80→8080. Principle of least privilege — container compromise hone pe attacker limited permissions mein rahega."*

### 7. Task Execution Role vs Task Role
> *"Dono alag hain. Task Execution Role infrastructure level ka hai — ECR pull aur CloudWatch logs likhna. Task Role application level ka hai — agar container ko S3 ya DynamoDB access karna ho. Dono alag rakhna least-privilege principle hai."*

---

## 🔧 Troubleshooting

| Error | Cause | Fix |
|---|---|---|
| `exec format error` | ARM64 image on AMD64 ECS | `--platform linux/amd64` use karo |
| `Permission denied port 80` | Non-root user can't bind <1024 | Port 8080 use karo |
| `504 Gateway Timeout` | ECS SG mein port 8080 allow nahi | ECS-SG mein 8080 rule add karo |
| `Essential container exited` | Container crash — CloudWatch logs dekho | `aws logs get-log-events` |
| `Service Linked Role error` | Pehli baar ECS use | `aws iam create-service-linked-role --aws-service-name ecs.amazonaws.com` |

---

## 🧹 Cleanup

```bash
./cleanup.sh
```

**Delete order matters:**
1. ECS Service (scale to 0 first)
2. ECS Cluster
3. ALB + Listeners + Target Groups
4. NAT Gateway (60s wait) + Elastic IP release
5. Security Groups
6. Subnets
7. Route Tables
8. Internet Gateway
9. VPC
10. IAM Role
11. ECR Repository
12. CloudWatch Log Group

> ⚠️ NAT Gateway + ALB = ~₹200-300/day — cleanup zaroori hai!

---

## 💰 Estimated Cost (if left running)

| Resource | Cost |
|---|---|
| NAT Gateway | ~$0.045/hr |
| ALB | ~$0.008/hr |
| ECS Fargate (2 tasks) | ~$0.01/hr |
| ECR Storage | ~$0.10/GB/month |
| **Total** | **~₹200-300/day** |

---

*Built as part of AWS SimuLearn — Isolation with Containers lab*
