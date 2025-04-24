#!/bin/bash

# Source the environment variables
source ../setenv.sh

# Export AWS credentials for the Python program
export AWS_PROFILE="${SPOKE2_PROFILE}"

# Print the AWS account being used (for verification)
echo "Using AWS Profile: ${AWS_PROFILE}"
AWS_ACCOUNT=$(aws sts get-caller-identity --query Account --output text)
echo "Deploying to AWS Account: ${AWS_ACCOUNT}"

# Install required Python packages
echo "Installing required Python packages..."
pip3 install --upgrade pip
pip3 install --no-build-isolation -r requirements.txt

# Run the Python program
echo "Starting Llama model deployment..."
python3 deploy_llama_model.py

# Check if the Python program executed successfully
if [ $? -eq 0 ]; then
    echo "Model deployment completed successfully"
else
    echo "Error: Model deployment failed"
    exit 1
fi
