#!/bin/bash
source setenv.sh

# Function to check if Docker is running
check_docker() {
    if ! docker info >/dev/null 2>&1; then
        echo "Error: Docker is not running or not properly configured."
        echo "Please ensure Docker Desktop is running and properly configured."
        echo "If using WSL2, make sure the Docker Desktop WSL2 integration is enabled."
        return 1
    fi
    return 0
}

# Create ECR repository and set global URI variable
createECRRepo() {
    echo "Creating ECR Repository"
    # Try to describe the repository first
    if ! aws ecr describe-repositories --repository-names llm-proxy --profile ${HUB_PROFILE} >/dev/null 2>&1; then
        echo "Creating new ECR Repository"
        if ! HUB_ECR_URI=$(aws ecr create-repository --repository-name llm-proxy --profile ${HUB_PROFILE} --query 'repository.repositoryUri' --output text); then
            echo "Failed to create ECR repository"
            return 1
        fi
    else
        echo "Repository already exists, getting URI"
        if ! HUB_ECR_URI=$(aws ecr describe-repositories --repository-names llm-proxy --profile ${HUB_PROFILE} --query 'repositories[0].repositoryUri' --output text); then
            echo "Failed to get repository URI"
            return 1
        fi
    fi
    echo "ECR Repository URI: ${HUB_ECR_URI}"
    return 0
}

buildContainer() {
    echo "Starting container build process..."
    
    # Check if Docker is running first
    if ! check_docker; then
        return 1
    fi

    # Get AWS account details
    if ! HUB_ACCOUNT_ID=$(aws sts get-caller-identity --profile ${HUB_PROFILE} --query 'Account' --output text); then
        echo "Failed to get AWS account ID"
        return 1
    fi

    if ! AWS_REGION=$(aws configure get region --profile ${HUB_PROFILE}); then
        echo "Failed to get AWS region"
        return 1
    fi

    # Check if app directory exists
    if [ ! -d "../app" ]; then
        echo "Error: Application directory not found at ../app/"
        return 1
    fi

    # Create or check hash file directory
    HASH_DIR="./.build-cache"
    mkdir -p "${HASH_DIR}"

    # Calculate new hash of app directory
    echo "Checking for changes in application code..."
    NEW_HASH=$(find ../app -type f -exec sha256sum {} \; | sort | sha256sum | cut -d' ' -f1)
    HASH_FILE="${HASH_DIR}/app-hash"
    
    # Check if rebuild is needed
    REBUILD=false
    if [ ! -f "${HASH_FILE}" ]; then
        echo "No previous build hash found, will build container"
        REBUILD=true
    else
        OLD_HASH=$(cat "${HASH_FILE}")
        if [ "${NEW_HASH}" != "${OLD_HASH}" ]; then
            echo "Changes detected in application code, will rebuild container"
            REBUILD=true
        else
            # Check if image exists in ECR
            if ! aws ecr describe-images \
                --repository-name llm-proxy \
                --image-ids imageTag=latest \
                --profile ${HUB_PROFILE} >/dev/null 2>&1; then
                echo "Image not found in ECR, will build container"
                REBUILD=true
            else
                echo "No changes detected in application code and image exists in ECR, skipping container build"
                return 0
            fi
        fi
    fi

    if [ "${REBUILD}" = true ]; then
        # Construct ECR URL
        url=https://${HUB_ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com

        # Login to ECR
        echo "Logging into ECR..."
        if ! aws ecr get-login-password --region ${AWS_REGION} --profile ${HUB_PROFILE} | docker login --username AWS --password-stdin ${url}; then
            echo "Failed to login to ECR"
            return 1
        fi

        # Check if Dockerfile exists
        if [ ! -f "../app/Dockerfile" ]; then
            echo "Error: Dockerfile not found in ../app/"
            return 1
        fi

        # Build the Docker image
        echo "Building Docker image..."
        if ! docker build -t ${HUB_ECR_URI}:latest ../app/; then
            echo "Failed to build Docker image"
            echo "Please check:"
            echo "1. Docker Desktop is running"
            echo "2. WSL2 integration is enabled (if using Windows)"
            echo "3. You have sufficient permissions"
            echo "4. The Dockerfile in ../app/ is valid"
            return 1
        fi

        # Push the Docker image to ECR
        echo "Pushing Docker image to ECR..."
        if ! docker push ${HUB_ECR_URI}:latest; then
            echo "Failed to push Docker image"
            return 1
        fi

        # Save new hash after successful build and push
        echo "${NEW_HASH}" > "${HASH_FILE}"
        echo "Successfully pushed Docker image to ${HUB_ECR_URI}:latest"
    fi

    return 0
}

deployHubStack() {
    echo "Deploying/Updating Hub Stack: $HUB_STACK_NAME with image: ${HUB_ECR_URI}:latest"
    
    # Check if template file exists
    if [ ! -f "../cloudformation/hubResources.yaml" ]; then
        echo "Error: CloudFormation template not found at ../cloudformation/hubResources.yaml"
        return 1
    fi

    # Check if stack exists
    if aws cloudformation describe-stacks --stack-name "$HUB_STACK_NAME" --profile "$HUB_PROFILE" >/dev/null 2>&1; then
        echo "Stack exists, checking for updates..."
        
        # Redirect stderr to a temporary file to capture potential error messages
        temp_error_file=$(mktemp)
        if ! aws cloudformation update-stack \
            --stack-name "$HUB_STACK_NAME" \
            --template-body file://../cloudformation/hubResources.yaml \
            --parameters \
                ParameterKey=ECRImage,ParameterValue="${HUB_ECR_URI}:latest" \
                ParameterKey=SpokeAccount,ParameterValue="$SPOKE_ACCOUNT_NUMBER" \
            --profile "$HUB_PROFILE" \
            --capabilities CAPABILITY_IAM CAPABILITY_NAMED_IAM 2>"$temp_error_file"; then
            
            # Check if no updates are to be performed
            if grep -q "No updates are to be performed" "$temp_error_file"; then
                echo "No updates needed for stack"
                rm "$temp_error_file"
                return 0
            else
                # If it's a different error, show it
                cat "$temp_error_file" >&2
                rm "$temp_error_file"
                echo "Failed to update CloudFormation stack"
                return 1
            fi
        fi
        rm "$temp_error_file"

        echo "Waiting for the Hub Stack update to complete..."
        if ! aws cloudformation wait stack-update-complete --stack-name "$HUB_STACK_NAME" --profile "$HUB_PROFILE"; then
            echo "Stack update failed or timed out"
            return 1
        fi
        echo "Hub Stack update completed."
    else
        echo "Stack does not exist, creating new stack..."
        if ! aws cloudformation create-stack \
            --stack-name "$HUB_STACK_NAME" \
            --template-body file://../cloudformation/hubResources.yaml \
            --parameters \
                ParameterKey=ECRImage,ParameterValue="${HUB_ECR_URI}:latest" \
                ParameterKey=SpokeAccount,ParameterValue="$SPOKE_ACCOUNT_NUMBER" \
            --profile "$HUB_PROFILE" \
            --capabilities CAPABILITY_IAM CAPABILITY_NAMED_IAM; then
            echo "Failed to create CloudFormation stack"
            return 1
        fi

        echo "Waiting for the Hub Stack to be created..."
        if ! aws cloudformation wait stack-create-complete --stack-name "$HUB_STACK_NAME" --profile "$HUB_PROFILE"; then
            echo "Stack creation failed or timed out"
            return 1
        fi
        echo "Hub Stack creation completed."
    fi

    echo "Retrieving VPC Endpoint Service Name..."
    if ! VPC_ENDPOINT_SERVICE_NAME=$(aws cloudformation describe-stacks \
        --stack-name "$HUB_STACK_NAME" \
        --profile "$HUB_PROFILE" \
        --query "Stacks[0].Outputs[?OutputKey=='VPCEndpointServiceName'].OutputValue" \
        --output text); then
        echo "Failed to retrieve VPC Endpoint Service Name"
        return 1
    fi
    
    echo "VPC Endpoint Service Name: $VPC_ENDPOINT_SERVICE_NAME"
    return 0
}




# Main execution
echo "Deploying resources for the Hub stack"
echo ""

if ! createECRRepo; then
    echo "Failed to setup ECR repository"
    exit 1
fi

if ! buildContainer; then
    echo "Failed to build and push container"
    exit 1
fi

if ! deployHubStack; then
    # Only exit with error if it's not a "no updates" case
    if [[ $? -ne 0 ]]; then
        echo "Failed to deploy Hub stack"
        exit 1
    fi
fi

echo "Completed deploying Hub Stack"

