#!/bin/bash

# Source the environment variables
source ./setenv.sh

delete_vpc_endpoint() {
    echo "Checking and deleting VPC endpoint..."
    # List VPC endpoints and get the ID
    ENDPOINT_ID=$(aws ec2 describe-vpc-endpoints \
        --filters "Name=tag:Name,Values=spoke-resource-vpc-endpoint" \
        --profile "$SPOKE_PROFILE" \
        --query 'VpcEndpoints[0].VpcEndpointId' \
        --output text)

    if [ -n "$ENDPOINT_ID" ] && [ "$ENDPOINT_ID" != "None" ]; then
        echo "Deleting VPC endpoint: $ENDPOINT_ID"
        aws ec2 delete-vpc-endpoints \
            --vpc-endpoint-ids "$ENDPOINT_ID" \
            --profile "$SPOKE_PROFILE"
        
        echo "Waiting for VPC endpoint deletion to complete..."
        while true; do
            if ! aws ec2 describe-vpc-endpoints \
                --vpc-endpoint-ids "$ENDPOINT_ID" \
                --profile "$SPOKE_PROFILE" &>/dev/null; then
                echo "VPC endpoint deleted successfully"
                break
            fi
            echo "Still waiting for deletion to complete..."
            sleep 10
        done
    else
        echo "No VPC endpoint found to delete"
    fi
    echo ""
}


delete_spoke_stack() {
    echo "Deleting Spoke Stack: $SPOKE_STACK_NAME"
    if aws cloudformation describe-stacks --stack-name "$SPOKE_STACK_NAME" --profile "$SPOKE_PROFILE" &>/dev/null; then
        aws cloudformation delete-stack \
            --stack-name "$SPOKE_STACK_NAME" \
            --profile "$SPOKE_PROFILE"

        echo "Waiting for Spoke Stack deletion to complete..."
        aws cloudformation wait stack-delete-complete \
            --stack-name "$SPOKE_STACK_NAME" \
            --profile "$SPOKE_PROFILE"
        echo "Spoke Stack deleted successfully"
    else
        echo "Spoke Stack does not exist"
    fi
    echo ""
}

delete_hub_stack() {
    echo "Deleting Hub Stack: $HUB_STACK_NAME"
    if aws cloudformation describe-stacks --stack-name "$HUB_STACK_NAME" --profile "$HUB_PROFILE" &>/dev/null; then
        aws cloudformation delete-stack \
            --stack-name "$HUB_STACK_NAME" \
            --profile "$HUB_PROFILE"

        echo "Waiting for Hub Stack deletion to complete..."
        aws cloudformation wait stack-delete-complete \
            --stack-name "$HUB_STACK_NAME" \
            --profile "$HUB_PROFILE"
        echo "Hub Stack deleted successfully"
    else
        echo "Hub Stack does not exist"
    fi
    echo ""
}

delete_ecr_repository() {
    echo "Deleting ECR repository"
    REPO_NAME="llm-proxy"
    
    # Check if repository exists
    if aws ecr describe-repositories \
        --repository-names "$REPO_NAME" \
        --profile "$HUB_PROFILE" &>/dev/null; then
        
        # Delete the repository and all images (force flag)
        aws ecr delete-repository \
            --repository-name "$REPO_NAME" \
            --force \
            --profile "$HUB_PROFILE"
        echo "ECR repository $REPO_NAME deleted"
    else
        echo "ECR repository $REPO_NAME does not exist"
    fi
    echo ""
}

# Main execution
echo "Starting cleanup of all resources..."
echo ""

delete_vpc_endpoint
delete_spoke_stack
delete_hub_stack
delete_ecr_repository

echo "Cleanup completed successfully!"
