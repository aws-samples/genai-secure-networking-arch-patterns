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

deleteVPCEndpointConnections() {
    echo "Rejecting and deleting any pending VPC endpoint connections"
    # Get the VPC endpoint service ID
    VPC_ENDPOINT_SERVICE_ID=$(aws --profile $HUB_PROFILE cloudformation describe-stacks \
        --stack-name $HUB_STACK_NAME \
        --query 'Stacks[0].Outputs[?OutputKey==`VPCEndpointServiceId`].OutputValue' \
        --output text)

    if [ -n "$VPC_ENDPOINT_SERVICE_ID" ]; then
        # Get all endpoint connections
        ENDPOINT_CONNECTIONS=$(aws --profile $HUB_PROFILE ec2 describe-vpc-endpoint-connections \
            --filters "Name=vpc-endpoint-service-id,Values=$VPC_ENDPOINT_SERVICE_ID" \
            --query 'VpcEndpointConnections[*].VpcEndpointId' \
            --output text)

        # Reject each connection
        for ENDPOINT_ID in $ENDPOINT_CONNECTIONS; do
            echo "Rejecting connection for endpoint: $ENDPOINT_ID"
            aws --profile $HUB_PROFILE ec2 reject-vpc-endpoint-connections \
                --vpc-endpoint-service-id $VPC_ENDPOINT_SERVICE_ID \
                --vpc-endpoint-ids $ENDPOINT_ID
        done
    fi
    echo "Completed rejecting VPC endpoint connections"
    echo ""
}

deleteECRRepository() {
    echo "Deleting ECR repository"
    REPO_NAME="llm-proxy"

    # Check if repository exists
    if aws --profile "$HUB_PROFILE" ecr describe-repositories --repository-names "$REPO_NAME" 2>/dev/null; then
        # Delete the repository and all images (force flag)
        aws --profile "$HUB_PROFILE" ecr delete-repository \
            --repository-name "$REPO_NAME" \
            --force

        echo "ECR repository $REPO_NAME deleted"
    else
        echo "ECR repository $REPO_NAME does not exist"
    fi
    echo ""
}

echo "Starting cleanup of all resources created in the hub and spoke accounts..."
echo ""

# Order matters here - delete spoke resources first, then hub
deleteVPCEndpointConnections
deleteSpokeResources
deleteHubResources
deleteECRRepository

echo "Cleanup completed!"
