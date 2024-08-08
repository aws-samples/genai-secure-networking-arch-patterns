#!/bin/bash

# Load the variables from the setenv.sh file
source setenv.sh

# Get the stack output values from the spoke stack
SUBNET_ID_1=$(aws --profile $SPOKE_PROFILE cloudformation describe-stacks --stack-name $SPOKE_STACK_NAME --query 'Stacks[0].Outputs[?OutputKey==`SubnetID1`].OutputValue' --output text)
SUBNET_ID_2=$(aws --profile $SPOKE_PROFILE cloudformation describe-stacks --stack-name $SPOKE_STACK_NAME --query 'Stacks[0].Outputs[?OutputKey==`SubnetID2`].OutputValue' --output text)
VPC_ID=$(aws --profile $SPOKE_PROFILE cloudformation describe-stacks --stack-name $SPOKE_STACK_NAME --query 'Stacks[0].Outputs[?OutputKey==`SpokeVPCID`].OutputValue' --output text)

# Get the transit gateway ID from the hub stack
TRANSIT_GATEWAY_ID=$(aws --profile $HUB_PROFILE cloudformation describe-stacks --stack-name $HUB_STACK_NAME --query 'Stacks[0].Outputs[?OutputKey==`TGWID`].OutputValue' --output text)

# Create the transit gateway attachment
echo "Creating Transit Gateway Attachment..."
TRANSIT_GATEWAY_ATTACHMENT_ID=$(aws --profile $SPOKE_PROFILE ec2 create-transit-gateway-vpc-attachment --transit-gateway-id $TRANSIT_GATEWAY_ID --vpc-id $VPC_ID --subnet-ids $SUBNET_ID_1 $SUBNET_ID_2 --query 'TransitGatewayVpcAttachment.TransitGatewayAttachmentId' --output text)

# Wait for the attachment to be available
ATTACHMENT_STATE="pending"
while [ "$ATTACHMENT_STATE" != "available" ]; do
    ATTACHMENT_STATE=$(aws --profile $SPOKE_PROFILE ec2 describe-transit-gateway-vpc-attachments --transit-gateway-attachment-ids $TRANSIT_GATEWAY_ATTACHMENT_ID --query 'TransitGatewayVpcAttachments[0].State' --output text)
    echo "Transit Gateway Attachment State: $ATTACHMENT_STATE"
    sleep 30
done

echo "Transit Gateway Attachment is now available."