#!/bin/bash

# Source the environment variables from parent directory
source ../setenv.sh

AWS_PROFILE_NAME="$1"

# Define endpoint names
spoke2="jumpstart-dft-meta-textgeneration-l-20250407-211433"
hub_public="jumpstart-dft-llama-3-2-1b-instruct-20250320-023845"
hub_private="jumpstart-dft-meta-textgeneration-l-20250320-191832"

# Use the value directly
ENDPOINT_NAME="${hub_private}"

# Function to check if command execution was successful
check_error() {
    if [ $? -ne 0 ]; then
        echo "Error: $1"
        exit 1
    fi
}

# Function to get endpoint configuration name from endpoint
get_endpoint_config() {
    local endpoint_name=$1
    local config_name=$(aws sagemaker describe-endpoint \
        --endpoint-name "$endpoint_name" \
        --profile "$AWS_PROFILE_NAME" \
        --query 'EndpointConfigName' \
        --output text)
    check_error "Failed to get endpoint configuration name"
    echo "$config_name"
}

# Function to get model name from endpoint config
get_model_name() {
    local config_name=$1
    local model_name=$(aws sagemaker describe-endpoint-config \
        --endpoint-config-name "$config_name" \
        --profile "$AWS_PROFILE_NAME" \
        --query 'ProductionVariants[0].ModelName' \
        --output text)
    check_error "Failed to get model name"
    echo "$model_name"
}

# Function to get VPC configuration from model
get_vpc_config() {
    local model_name=$1
    aws sagemaker describe-model \
        --model-name "$model_name" \
        --profile "$AWS_PROFILE_NAME" \
        --query 'VpcConfig' \
        --output json
    check_error "Failed to get VPC configuration"
}

# Debug information
echo "Debug: HUB_PROFILE = $HUB_PROFILE"
echo "Debug: SPOKE2_PROFILE = $SPOKE2_PROFILE"
echo "Debug: Provided AWS_PROFILE_NAME = $AWS_PROFILE_NAME"

# Check if AWS profile is provided
if [ -z "$AWS_PROFILE_NAME" ]; then
    echo "Usage: $0 <aws-profile-name>"
    echo "Example: $0 \$HUB_PROFILE"
    exit 1
fi

echo "Getting VPC configuration for endpoint: $ENDPOINT_NAME"
echo "Using AWS Profile: $AWS_PROFILE_NAME"
echo "----------------------------------------"

# Get the endpoint configuration name
CONFIG_NAME=$(get_endpoint_config "$ENDPOINT_NAME")
echo "Endpoint Config Name: $CONFIG_NAME"
echo "----------------------------------------"

# Get the model name
MODEL_NAME=$(get_model_name "$CONFIG_NAME")
echo "Model Name: $MODEL_NAME"
echo "----------------------------------------"

# Get and display VPC configuration
echo "VPC Configuration:"
get_vpc_config "$MODEL_NAME" | jq '.'
