#!/bin/bash

# Load the variables from the setenv.sh file
source setenv.sh

# Get the VPC ID and Internet Gateway ID
VPC_ID=$(aws cloudformation describe-stack-resources --stack-name "$HUB_STACK_NAME" --profile "$HUB_PROFILE" --logical-resource-id ConsumerVPC --query "StackResources[0].PhysicalResourceId" --output text)
IGW_ID=$(aws cloudformation describe-stack-resources --stack-name "$HUB_STACK_NAME" --profile "$HUB_PROFILE" --logical-resource-id InternetGateway --query "StackResources[0].PhysicalResourceId" --output text)

echo "Detaching Internet Gateway $IGW_ID from VPC $VPC_ID"
aws ec2 detach-internet-gateway --internet-gateway-id $IGW_ID --vpc-id $VPC_ID --profile "$HUB_PROFILE"

