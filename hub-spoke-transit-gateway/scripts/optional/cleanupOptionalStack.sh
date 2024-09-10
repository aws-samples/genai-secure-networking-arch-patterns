#!/bin/bash

# Load the variables from the setenv.sh file
source ../setenv.sh

# Function to deploy the Spoke2 Stack for Tenant2
deleteHubResourcesForTenant2() {
    ## Delete the Hub Stack
    echo "Deleting the optional resources created in the Hub Stack: $HUB_OPTIONAL_STACK_NAME"
    aws cloudformation delete-stack \
        --stack-name "$HUB_OPTIONAL_STACK_NAME" \
        --profile "$HUB_PROFILE"

    # Wait for the Hub Stack deletion to complete
    echo "Waiting for the optional resources in the Hub account to be deleted..."
    aws cloudformation wait stack-delete-complete \
        --stack-name "$HUB_OPTIONAL_STACK_NAME" \
        --profile "$HUB_PROFILE"
    echo "Deleted optional resources in the Hub account"
}

deleteSpokeResourcesForTenant2() {
    ## Delete the Spoke2 Stack
    echo "Deleting the resources created for Tenant2 in Spoke Stack: $SPOKE2_STACK_NAME"
    aws cloudformation delete-stack \
        --stack-name "$SPOKE2_STACK_NAME" \
        --profile "$SPOKE2_PROFILE"

    # Wait for the Spoke Stack deletion to complete
    echo "Waiting for the Spoke Stack to be deleted..."
    aws cloudformation wait stack-delete-complete \
        --stack-name "$SPOKE2_STACK_NAME" \
        --profile "$SPOKE2_PROFILE"
    echo "Delete resources for Tenant2 in the Spoke2 account"    
}

deleteTGWAttachmentForTenant2() {
    echo "Deleting the TGW Attachment in spoke account for Tenant2"
    # Get the transit gateway ID from the hub stack
    TRANSIT_GATEWAY_ID=$(aws --profile $HUB_PROFILE cloudformation describe-stacks --stack-name $HUB_STACK_NAME --query 'Stacks[0].Outputs[?OutputKey==`TGWID`].OutputValue' --output text)

    # Get the transit gateway attachment ID
    TRANSIT_GATEWAY_ATTACHMENT_ID=$(aws --profile $SPOKE2_PROFILE ec2 describe-transit-gateway-vpc-attachments --filters "Name=transit-gateway-id,Values=$TRANSIT_GATEWAY_ID" --query 'TransitGatewayVpcAttachments[0].TransitGatewayAttachmentId' --output text)

    # Delete the transit gateway attachment
    aws --profile $SPOKE2_PROFILE ec2 delete-transit-gateway-vpc-attachment --transit-gateway-attachment-id $TRANSIT_GATEWAY_ATTACHMENT_ID

    # Wait for the attachment to be deleted
    ATTACHMENT_STATE="deleting"
    while [ "$ATTACHMENT_STATE" != "deleted" ]; do
        ATTACHMENT_STATE=$(aws --profile $SPOKE2_PROFILE ec2 describe-transit-gateway-vpc-attachments --transit-gateway-attachment-ids $TRANSIT_GATEWAY_ATTACHMENT_ID --query 'TransitGatewayVpcAttachments[0].State' --output text 2>/dev/null)
        if [ -z "$ATTACHMENT_STATE" ]; then
            echo "Transit Gateway Attachment in spoke account for Tenant2 has been deleted."
            break
        else
            echo "Transit Gateway Attachment State: $ATTACHMENT_STATE"
            sleep 30
        fi
    done
}

deleteHTTPSListener() {
    echo "Deleting HTTPS listener"
    # Get the required variables
    LOAD_BALANCER_ARN=$(aws --profile $HUB_PROFILE cloudformation describe-stacks --stack-name $HUB_STACK_NAME --query 'Stacks[0].Outputs[?OutputKey==`ALBArn`].OutputValue' --output text)
    if [ -z "$LOAD_BALANCER_ARN" ]; then
        echo "Error: LOAD_BALANCER_ARN not found"
        return 1
    fi

    LISTENER_ARN=$(aws --profile $HUB_PROFILE elbv2 describe-listeners --load-balancer-arn "$LOAD_BALANCER_ARN" --query 'Listeners[?Protocol==`HTTPS`].ListenerArn' --output text)
    if [ -z "$LISTENER_ARN" ]; then
        echo "Error: HTTPS listener does not exist. Nothing to delete"
        return 1
    fi

    echo "Deleting the HTTPS listener: $LISTENER_ARN"

    # Delete the HTTPS listener
    aws --profile $HUB_PROFILE elbv2 delete-listener --listener-arn "$LISTENER_ARN" --output text --query 'ResponseMetadata.HTTPStatusCode'

    # Check if the delete operation was successful
    if [ $? -eq 0 ]; then
        echo "HTTPS listener deleted: $LISTENER_ARN"
    else
        echo "Error deleting HTTPS listener"
        return 1
    fi
}

echo "This script will delete any optional resources created. These can include the HTTPS listener, the Transit Gateway VPC Attachments and CloudFormation stacks"
deleteHTTPSListener
deleteTGWAttachmentForTenant2
deleteSpokeResourcesForTenant2
deleteHubResourcesForTenant2
echo "Optional stack cleanup completed!"