#!/bin/bash

# Load the variables from the setenv.sh file
source setenv.sh

# Get the stack output values from the hub stack
HUB_PRIVATE_ROUTE_TABLE_1=$(aws --profile $HUB_PROFILE cloudformation describe-stacks --stack-name $HUB_STACK_NAME --query 'Stacks[0].Outputs[?OutputKey==`HubPrivateRouteTable1`].OutputValue' --output text)
HUB_PRIVATE_ROUTE_TABLE_2=$(aws --profile $HUB_PROFILE cloudformation describe-stacks --stack-name $HUB_STACK_NAME --query 'Stacks[0].Outputs[?OutputKey==`HubPrivateRouteTable2`].OutputValue' --output text)
TGWID=$(aws --profile $HUB_PROFILE cloudformation describe-stacks --stack-name $HUB_STACK_NAME --query 'Stacks[0].Outputs[?OutputKey==`TGWID`].OutputValue' --output text)

# Get the stack output values from the spoke stack
SPOKE_PRIVATE_ROUTE_TABLE_1=$(aws --profile $SPOKE_PROFILE cloudformation describe-stacks --stack-name $SPOKE_STACK_NAME --query 'Stacks[0].Outputs[?OutputKey==`SpokePrivateRouteTable1`].OutputValue' --output text)
SPOKE_PRIVATE_ROUTE_TABLE_2=$(aws --profile $SPOKE_PROFILE cloudformation describe-stacks --stack-name $SPOKE_STACK_NAME --query 'Stacks[0].Outputs[?OutputKey==`SpokePrivateRouteTable2`].OutputValue' --output text)

# Add routes to the hub private route tables
echo "Updating route table $HUB_PRIVATE_ROUTE_TABLE_1 in $HUB_ACCOUNT_NUMBER - Routing requests to 10.0.0.0/8 to TGW"
aws --profile $HUB_PROFILE ec2 create-route --route-table-id $HUB_PRIVATE_ROUTE_TABLE_1 --destination-cidr-block 10.0.0.0/8 --transit-gateway-id $TGWID
if [ $? -eq 0 ]; then
    echo "Route added successfully to $HUB_PRIVATE_ROUTE_TABLE_1"
else
    echo "Failed to add route to $HUB_PRIVATE_ROUTE_TABLE_1"
fi

echo "Updating route table $HUB_PRIVATE_ROUTE_TABLE_2 in $HUB_ACCOUNT_NUMBER - Routing requests to 10.0.0.0/8 to TGW"
aws --profile $HUB_PROFILE ec2 create-route --route-table-id $HUB_PRIVATE_ROUTE_TABLE_2 --destination-cidr-block 10.0.0.0/8 --transit-gateway-id $TGWID
if [ $? -eq 0 ]; then
    echo "Route added successfully to $HUB_PRIVATE_ROUTE_TABLE_2"
else
    echo "Failed to add route to $HUB_PRIVATE_ROUTE_TABLE_2"
fi

# Add routes to the spoke private route tables
echo "Updating route table $SPOKE_PRIVATE_ROUTE_TABLE_1 in $SPOKE_ACCOUNT_NUMBER - Routing requests to 10.0.0.0/8 to TGW"
aws --profile $SPOKE_PROFILE ec2 create-route --route-table-id $SPOKE_PRIVATE_ROUTE_TABLE_1 --destination-cidr-block 10.0.0.0/8 --transit-gateway-id $TGWID
if [ $? -eq 0 ]; then
    echo "Route added successfully to $SPOKE_PRIVATE_ROUTE_TABLE_1"
else
    echo "Failed to add route to $SPOKE_PRIVATE_ROUTE_TABLE_1"
fi

echo "Updating route table $SPOKE_PRIVATE_ROUTE_TABLE_2 in $SPOKE_ACCOUNT_NUMBER - Routing requests to 10.0.0.0/8 to TGW"
aws --profile $SPOKE_PROFILE ec2 create-route --route-table-id $SPOKE_PRIVATE_ROUTE_TABLE_2 --destination-cidr-block 10.0.0.0/8 --transit-gateway-id $TGWID
if [ $? -eq 0 ]; then
    echo "Route added successfully to $SPOKE_PRIVATE_ROUTE_TABLE_2"
else
    echo "Failed to add route to $SPOKE_PRIVATE_ROUTE_TABLE_2"
fi