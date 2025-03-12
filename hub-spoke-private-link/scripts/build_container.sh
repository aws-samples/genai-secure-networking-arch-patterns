#!/bin/bash

# Load the variables from the setenv.sh file
source setenv.sh

# Check if the ECR repository URI is provided as an argument
if [ -z "$1" ]; then
    echo "Please provide the ECR Repository URI as an argument."
    exit 1
fi

# Extract AWS account ID and region from the ECR repository URI
ECR_URI=$1

# Get the account ID using STS
HUB_ACCOUNT_ID=$(aws sts get-caller-identity --profile ${HUB_PROFILE} --query 'Account' --output text)
echo "Hub Account ID: $HUB_ACCOUNT_ID"

# Get the current region using STS
AWS_REGION=$(aws configure get region --profile ${HUB_PROFILE})
echo "AWS Region: $AWS_REGION"


url=https://${HUB_ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com
echo "Docker URL: $url"

# Login to ECR
aws ecr get-login-password --region ${AWS_REGION}  --profile ${HUB_PROFILE} | docker login --username AWS --password-stdin ${url}

# Build the Docker image
docker build --no-cache -t ${ECR_URI}:latest ../app/

# Push the Docker image to ECR
docker push ${ECR_URI}:latest

echo "Docker image pushed to ${ECR_URI}:latest"
