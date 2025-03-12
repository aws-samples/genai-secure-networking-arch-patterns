#!/bin/bash

# Load the variables from the setenv.sh file
source setenv.sh

# Get the transit gateway ID from the hub stack
TRANSIT_GATEWAY_ID=$(aws --profile $HUB_PROFILE cloudformation describe-stacks --stack-name $HUB_STACK_NAME --query 'Stacks[0].Outputs[?OutputKey==`TGWID`].OutputValue' --output text)

# Get the transit gateway attachment ID
TRANSIT_GATEWAY_ATTACHMENT_ID=$(aws --profile $SPOKE_PROFILE ec2 describe-transit-gateway-vpc-attachments --filters "Name=transit-gateway-id,Values=$TRANSIT_GATEWAY_ID" --query 'TransitGatewayVpcAttachments[0].TransitGatewayAttachmentId' --output text)

# Delete the transit gateway attachment
aws --profile $SPOKE_PROFILE ec2 delete-transit-gateway-vpc-attachment --transit-gateway-attachment-id $TRANSIT_GATEWAY_ATTACHMENT_ID

# Wait for the attachment to be deleted
ATTACHMENT_STATE="deleting"
while [ "$ATTACHMENT_STATE" != "deleted" ]; do
    ATTACHMENT_STATE=$(aws --profile $SPOKE_PROFILE ec2 describe-transit-gateway-vpc-attachments --transit-gateway-attachment-ids $TRANSIT_GATEWAY_ATTACHMENT_ID --query 'TransitGatewayVpcAttachments[0].State' --output text 2>/dev/null)
    if [ -z "$ATTACHMENT_STATE" ]; then
        echo "Transit Gateway Attachment has been deleted."
        break
    else
        echo "Transit Gateway Attachment State: $ATTACHMENT_STATE"
        sleep 30
    fi
done