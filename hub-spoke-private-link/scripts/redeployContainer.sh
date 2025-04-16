#!/bin/bash

# Source environment variables
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [ ! -f "${SCRIPT_DIR}/setenv.sh" ]; then
    echo "Error: setenv.sh not found in ${SCRIPT_DIR}"
    exit 1
fi

source "${SCRIPT_DIR}/setenv.sh"


# Function to check if Docker daemon is running
check_docker() {
    if ! docker info >/dev/null 2>&1; then
        echo "Error: Docker daemon is not running"
        exit 1
    fi
}

# Function to get CloudFormation outputs
get_cf_output() {
    local output_key=$1
    aws cloudformation describe-stacks \
        --stack-name ${HUB_STACK_NAME} \
        --query "Stacks[0].Outputs[?OutputKey=='${output_key}'].OutputValue" \
        --output text \
        --profile ${HUB_PROFILE}
}

# Main execution
echo "Starting container redeployment process..."
echo "Using AWS Profile: ${HUB_PROFILE}"
echo "Using Stack Name: ${HUB_STACK_NAME}"

# Check Docker daemon
check_docker

# Get ECS deployment values from CloudFormation outputs
echo "Retrieving ECS configuration from CloudFormation..."
CLUSTER_NAME=$(get_cf_output "ECSClusterName")
SERVICE_NAME=$(get_cf_output "ECSServiceName")
TASK_FAMILY=$(get_cf_output "ECSTaskDefinitionFamily")

if [ -z "$CLUSTER_NAME" ] || [ -z "$SERVICE_NAME" ] || [ -z "$TASK_FAMILY" ]; then
    echo "Error: Failed to retrieve required ECS configuration from CloudFormation"
    exit 1
fi

echo "Retrieved configuration:"
echo "Cluster: ${CLUSTER_NAME}"
echo "Service: ${SERVICE_NAME}"
echo "Task Definition Family: ${TASK_FAMILY}"

# Register new task definition
echo "Retrieving current task definition..."
TASK_DEFINITION=$(aws ecs describe-task-definition \
    --task-definition ${TASK_FAMILY} \
    --profile ${HUB_PROFILE})

if [ $? -ne 0 ]; then
    echo "Error: Failed to retrieve current task definition"
    exit 1
fi

echo "Creating new task definition..."
NEW_TASK_DEF=$(echo $TASK_DEFINITION | jq '.taskDefinition | del(.taskDefinitionArn) | del(.revision) | del(.status) | del(.requiresAttributes) | del(.compatibilities) | del(.registeredAt) | del(.registeredBy)')

NEW_TASK_DEF_ARN=$(aws ecs register-task-definition \
    --profile ${HUB_PROFILE} \
    --cli-input-json "${NEW_TASK_DEF}" \
    --query 'taskDefinition.taskDefinitionArn' \
    --output text)

if [ $? -ne 0 ]; then
    echo "Error: Failed to register new task definition"
    exit 1
fi

echo "New task definition registered: ${NEW_TASK_DEF_ARN}"

# Update the service
echo "Updating ECS service..."
aws ecs update-service \
    --cluster ${CLUSTER_NAME} \
    --service ${SERVICE_NAME} \
    --task-definition ${NEW_TASK_DEF_ARN} \
    --profile ${HUB_PROFILE} \
    --output text > /dev/null

if [ $? -ne 0 ]; then
    echo "Error: Failed to update ECS service"
    exit 1
fi

echo "Service update initiated successfully"
echo "Monitoring deployment status..."

# Monitor deployment status
while true; do
    DEPLOYMENT_STATUS=$(aws ecs describe-services \
        --cluster ${CLUSTER_NAME} \
        --services ${SERVICE_NAME} \
        --profile ${HUB_PROFILE} \
        --query 'services[0].deployments[0].rolloutState' \
        --output text)
    
    echo "Deployment status: ${DEPLOYMENT_STATUS}"
    
    if [ "$DEPLOYMENT_STATUS" == "COMPLETED" ]; then
        echo "Deployment completed successfully"
        break
    elif [ "$DEPLOYMENT_STATUS" == "FAILED" ]; then
        echo "Deployment failed"
        exit 1
    fi
    
    sleep 30
done

echo "Container redeployment process completed"
