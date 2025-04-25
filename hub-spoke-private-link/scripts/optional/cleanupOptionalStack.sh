#!/bin/bash

# Load the variables from the setenv.sh file
source ../setenv.sh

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

deleteSageMakerResources() {
    # Extract endpoint name from TENANT2_SM_INFERENCE_ENDPOINT
    endpoint_name=$(echo "$TENANT2_SM_INFERENCE_ENDPOINT" | awk -F'/' '{print $NF}')
    echo "Checking SageMaker resources for endpoint: $endpoint_name"

    # Check if endpoint exists first
    if aws sagemaker describe-endpoint \
        --endpoint-name "$endpoint_name" \
        --profile "$SPOKE2_PROFILE" >/dev/null 2>&1; then
        
        # Get endpoint config name
        endpoint_config_name=$(aws sagemaker describe-endpoint \
            --endpoint-name "$endpoint_name" \
            --profile "$SPOKE2_PROFILE" \
            --query 'EndpointConfigName' \
            --output text)
        
        # Get model name from endpoint config
        model_name=$(aws sagemaker describe-endpoint-config \
            --endpoint-config-name "$endpoint_config_name" \
            --profile "$SPOKE2_PROFILE" \
            --query 'ProductionVariants[0].ModelName' \
            --output text)
        
        echo "Found existing endpoint, deleting..."
        aws sagemaker delete-endpoint \
            --endpoint-name "$endpoint_name" \
            --profile "$SPOKE2_PROFILE"

        echo "Waiting for endpoint deletion to complete..."
        aws sagemaker wait endpoint-deleted \
            --endpoint-name "$endpoint_name" \
            --profile "$SPOKE2_PROFILE"
        
        # Delete endpoint config if it exists
        echo "Deleting endpoint configuration: $endpoint_config_name"
        aws sagemaker delete-endpoint-config \
            --endpoint-config-name "$endpoint_config_name" \
            --profile "$SPOKE2_PROFILE"
        
        # Delete model if it exists
        echo "Deleting model: $model_name"
        aws sagemaker delete-model \
            --model-name "$model_name" \
            --profile "$SPOKE2_PROFILE"
    else
        echo "✓ SageMaker endpoint not found - likely already deleted"
    fi

    echo "SageMaker resource cleanup completed!"
}

deleteResourceEndpoint() {
    # Get the VPC endpoint ID with the specific tag
    local vpc_endpoint_id=$(aws ec2 describe-vpc-endpoints \
        --filters "Name=tag:Name,Values=spoke-resource-vpc-endpoint" \
        --query 'VpcEndpoints[0].VpcEndpointId' \
        --profile "$SPOKE2_PROFILE" \
        --output text)

    # Check if endpoint exists
    if [[ "$vpc_endpoint_id" != "None" && -n "$vpc_endpoint_id" ]]; then
        echo "Deleting VPC Resource Endpoint: $vpc_endpoint_id"
        
        aws ec2 delete-vpc-endpoints \
            --vpc-endpoint-ids "$vpc_endpoint_id" \
            --profile "$SPOKE2_PROFILE"

        # Poll until the endpoint is deleted
        echo "Waiting for VPC endpoint deletion to complete..."
        while aws ec2 describe-vpc-endpoints \
            --vpc-endpoint-ids "$vpc_endpoint_id" \
            --profile "$SPOKE2_PROFILE" >/dev/null 2>&1; do
            echo "  Still deleting..."
            sleep 5
        done
        
        echo "✓ VPC Resource Endpoint deleted successfully"
    else
        echo "✓ No VPC Resource Endpoint found with tag 'spoke-resource-vpc-endpoint' - likely already deleted"
    fi
}


echo "This script will delete any optional resources created."
deleteSageMakerResources
deleteResourceEndpoint
deleteSpokeResourcesForTenant2
echo "Optional stack cleanup completed!"