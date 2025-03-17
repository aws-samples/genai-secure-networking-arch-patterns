#!/bin/bash

# Load the variables from the setenv.sh file
source setenv.sh

# Function to get the VPC Endpoint Service ID from hub stack
getHubStackOutputs() {
    echo "Retrieving Hub Stack outputs..."
    
    VPC_ENDPOINT_SERVICE_ID=$(aws cloudformation describe-stacks \
        --stack-name "$HUB_STACK_NAME" \
        --query "Stacks[0].Outputs[?OutputKey=='VPCEndpointServiceName'].OutputValue | [0]" \
        --profile "$HUB_PROFILE" \
        --output text)
    
    if [ -z "$VPC_ENDPOINT_SERVICE_ID" ]; then
        echo "Failed to get VPC Endpoint Service ID from hub stack"
        return 1
    fi

    echo "VPC Endpoint Service ID: $VPC_ENDPOINT_SERVICE_ID"
    return 0
}

# Function to get pending VPC endpoint connections
getPendingConnections() {
    echo "Getting pending VPC endpoint connections..."
    
    PENDING_ENDPOINTS=$(aws ec2 describe-vpc-endpoint-connections \
        --filters Name=vpc-endpoint-state,Values=pendingAcceptance \
        --query 'VpcEndpointConnections[*].VpcEndpointId' \
        --profile "$HUB_PROFILE" \
        --output text)

    if [ -z "$PENDING_ENDPOINTS" ]; then
        echo "No pending VPC endpoint connections found."
        return 1
    fi

    echo "Found pending connections: $PENDING_ENDPOINTS"
    return 0
}

# Function to accept VPC endpoint connections
acceptEndpointConnections() {
    echo "Accepting VPC endpoint connections..."
    
    aws ec2 accept-vpc-endpoint-connections \
        --service-id "$VPC_ENDPOINT_SERVICE_ID" \
        --vpc-endpoint-ids $PENDING_ENDPOINTS \
        --profile "$HUB_PROFILE"

    if [ $? -ne 0 ]; then
        echo "Failed to accept VPC endpoint connections"
        return 1
    fi

    return 0
}

# Function to wait for connections to be accepted
waitForConnectionsAcceptance() {
    echo "Waiting for connections to be accepted..."
    
    for endpoint_id in $PENDING_ENDPOINTS; do
        connection_status="pendingAcceptance"
        while [ "$connection_status" = "pendingAcceptance" ]; do
            connection_status=$(aws ec2 describe-vpc-endpoint-connections \
                --filters Name=vpc-endpoint-id,Values=$endpoint_id \
                --query 'VpcEndpointConnections[0].VpcEndpointState' \
                --profile "$HUB_PROFILE" \
                --output text)
            echo "VPC Endpoint $endpoint_id connection status: $connection_status"
            sleep 10
        done
    done

    echo "All VPC Endpoint connections have been processed."
    return 0
}

# Main execution
echo "Processing VPC Endpoint connections..."

# Get Hub Stack outputs
if ! getHubStackOutputs; then
    echo "Failed to get hub stack outputs."
    exit 1
fi

# Get pending connections
if ! getPendingConnections; then
    echo "No pending connections to process."
    exit 0
fi

# Accept the connections
if ! acceptEndpointConnections; then
    echo "Failed to accept endpoint connections."
    exit 1
fi

# Wait for acceptance
if ! waitForConnectionsAcceptance; then
    echo "Failed while waiting for connections acceptance."
    exit 1
fi

echo "Successfully processed all VPC Endpoint connections."
exit 0
