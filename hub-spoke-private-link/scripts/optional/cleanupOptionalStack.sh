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

echo "This script will delete any optional resources created."
deleteSpokeResourcesForTenant2
echo "Optional stack cleanup completed!"