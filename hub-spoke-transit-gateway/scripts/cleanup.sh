#!/bin/bash

# Load the variables from the setenv.sh file
source setenv.sh

deleteHubResources() {
    ## Delete the Hub Stack
    echo "Deleting the core resources created in the Hub Stack: $HUB_STACK_NAME"
    aws cloudformation delete-stack \
        --stack-name "$HUB_STACK_NAME" \
        --profile "$HUB_PROFILE"

    # Wait for the Hub Stack deletion to complete
    echo "Waiting for the core resources in the Hub account to be deleted..."
    aws cloudformation wait stack-delete-complete \
        --stack-name "$HUB_STACK_NAME" \
        --profile "$HUB_PROFILE"
    echo "Deleted core resources in the Hub account"
    echo ""
}

deleteSpokeResources() {
    ## Delete the Spoke Stack
    echo "Deleting the resources created for Tenant1 in Spoke Stack: $SPOKE_STACK_NAME"
    aws cloudformation delete-stack \
        --stack-name "$SPOKE_STACK_NAME" \
        --profile "$SPOKE_PROFILE"

    # Wait for the Spoke Stack deletion to complete
    echo "Waiting for the Spoke Stack to be deleted..."
    aws cloudformation wait stack-delete-complete \
        --stack-name "$SPOKE_STACK_NAME" \
        --profile "$SPOKE_PROFILE"
    echo "Deleted resources for Tenant1 in the Spoke1 account"    
    echo ""
}

deleteTGWAttachment() {
    echo "Deleting the TGW Attachment in spoke account for Tenant1"
    # Get the transit gateway ID from the hub stack
    TRANSIT_GATEWAY_ID=$(aws --profile $HUB_PROFILE cloudformation describe-stacks --stack-name $HUB_STACK_NAME --query 'Stacks[0].Outputs[?OutputKey==`TGWID`].OutputValue' --output text)

    # Get the transit gateway attachment ID
    TRANSIT_GATEWAY_ATTACHMENT_ID=$(aws --profile $SPOKE_PROFILE ec2 describe-transit-gateway-vpc-attachments --filters "Name=transit-gateway-id,Values=$TRANSIT_GATEWAY_ID" --query 'TransitGatewayVpcAttachments[0].TransitGatewayAttachmentId' --output text)
    if [ -z "$TRANSIT_GATEWAY_ATTACHMENT_ID" ] || [ "$TRANSIT_GATEWAY_ATTACHMENT_ID" == "None" ]; then
        echo "VPC TGW Attachment does not exist in spoke account. Nothing to delete"
        return 1
    fi
    # Delete the transit gateway attachment
    aws --profile $SPOKE_PROFILE ec2 delete-transit-gateway-vpc-attachment --transit-gateway-attachment-id $TRANSIT_GATEWAY_ATTACHMENT_ID

    # Wait for the attachment to be deleted
    ATTACHMENT_STATE="deleting"
    while [ "$ATTACHMENT_STATE" != "deleted" ]; do
        ATTACHMENT_STATE=$(aws --profile $SPOKE_PROFILE ec2 describe-transit-gateway-vpc-attachments --transit-gateway-attachment-ids $TRANSIT_GATEWAY_ATTACHMENT_ID --query 'TransitGatewayVpcAttachments[0].State' --output text 2>/dev/null)
        if [ -z "$ATTACHMENT_STATE" ]; then
            echo "Transit Gateway Attachment in spoke account for Tenant2 has been deleted."
            break
        else
            echo "Transit Gateway Attachment State: $ATTACHMENT_STATE"
            sleep 30
        fi
    done
    echo ""
}

deleteLambdaLayerBucket(){
    # Cleanup and delete the bucket
    echo "Cleaning up and deleting the lambda layer bucket"
    HUB_STACK_NAME_LOWER=${HUB_STACK_NAME,,}
    export ARTIFACT_BUCKET_NAME="${HUB_STACK_NAME_LOWER}-${HUB_ACCOUNT_NUMBER}-lambda-layer"

    # List all objects in the bucket
    aws --profile "$HUB_PROFILE" s3 ls "s3://$ARTIFACT_BUCKET_NAME" --recursive --human-readable --summarize
    # Delete all objects in the bucket
    aws --profile "$HUB_PROFILE" s3 rm "s3://$ARTIFACT_BUCKET_NAME" --recursive
    # Delete the bucket
    aws --profile "$HUB_PROFILE" s3 rb "s3://$ARTIFACT_BUCKET_NAME" --force
    echo "Cleanup and deletion of lambda layer bucket completed"    
    echo ""
}


echo "Deleting all resources created in the hub and spoke accounts."
echo ""
deleteTGWAttachment
deleteSpokeResources
deleteHubResources
deleteLambdaLayerBucket
echo "Cleanup completed!"