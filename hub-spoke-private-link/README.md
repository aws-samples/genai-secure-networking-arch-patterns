# Scaling Generative AI Use Cases, Part 2: Multi-tenant Hub and spoke Architecture using PrivateLink and LiteLLM

This repository contains the implementation code and deployment instructions for the architecture described in the AWS blog post series "Scale generative AI use cases with Hub and spoke architecture". Specifically, this ReadMe corresponds to Part 2 of the series, which focuses on using AWS Resource VPC endpoint for cross account resource sharing and implementing a LLM Gateway using LiteLLM


![Hub and Spoke Architecture](./img/GenAI-Arch-Patterns-Hub-and-Spoke-PLResourceGW-Part2.png)

## Table of Contents
1. [Introduction](#introduction)
2. [Prerequisites](#prerequisites)
3. [Deployment Steps](#deployment-steps)
   - [Initial Setup](#initial-setup)
   - [Core Deployment](#core-deployment)
   - [Validation](#validation)
   - [Optional Steps](#optional-steps)
4. [Cleanup](#cleanup)

## Introduction

In Part 1, we discussed how to implement a Hub and Spoke architecture for Generative AI applications using Transit Gateway for cross-VPC interconnectivity. In this solution, Part 2, we show how to achieve cross-VPC connectivity using resource VPC endpoints, powered by AWS Private Link. We deploy a LLM Gateway built using LiteLLM library, an open-source library that provides a unified interface to various backend models including those hosted an Amazon Bedrock and Amazon SageMaker real-time inference endpoints. We share this LLM Gateway privately across VPCs using the resource VPC endpoints.

The architecture showcased here features:

- A centralized hub account for platform abstractions and shared services
- A LLM Gateway using LiteLLM library running on an Amazon ECS Fargate in the hub account. 
- Multi-tenant support with secure routing based on user authorization
    - One tenant accounts serves Amazon Nova model through Amazon Bedrock
    - Another tenant account serves a Meta Llama 3.2 1B Instruct model through a SageMaker real-time inference endpoint
- Resource VPC endpoints for privately sharing the LLM Gateway with other VPCs

Refer to the blog post for architecture overview and design considerations.

## Prerequisites

### For Core Deployment
- Two AWS accounts: one hub account and one spoke account
- AWS CLI installed and configured
- Access to the `amazon.nova-pro-v1:0` model in the spoke account

### For Optional Deployment
The steps in the optional deployment demonstrate the process of onboarding new tenants that use a SageMaker hosted model.
- A third AWS account (for the second tenant)
- Access to deploy `Meta Llama 3.2 1B Instruct` model from SageMaker JumpStart which requires accepting EULA.

## Deployment Steps

### Initial Setup
To deploy the solution, these are the prerequisites that should be installed on your workstation

1. Set up AWS CLI profiles for "hub-account" and "spoke-account"
2. Install Docker
3. Clone the repository:

   ```bash
   git clone git@github.com:aws-samples/genai-secure-networking-arch-patterns.git
   cd genai-secure-patterns/hub-spoke-private-link/scripts
   ```

4. Update `setenv.sh` with your account details and key pair name:

    ```bash
    #!/bin/bash

    # Set the profile names
    SPOKE_PROFILE="spoke-account"
    HUB_PROFILE="hub-account"

    # Set the stack names
    SPOKE_STACK_NAME="PVLink-GenAI-Spoke-Stack"
    HUB_STACK_NAME="PVLink-GenAI-Hub-Stack"

    # Set the parameter values
    SPOKE_ACCOUNT_NUMBER="<spoke_account_number>"
    HUB_ACCOUNT_NUMBER="<hub_account_number>"
    TENANT1_MODEL="bedrock/anthropic.claude-3-sonnet-20240229-v1:0"

    ######Variables for optional steps######
    #SPOKE2_PROFILE="spoke2-account"
    #SPOKE2_STACK_NAME="PVLink-GenAI-Spoke2-Stack"
    #TENANT2_SM_INFERENCE_ENDPOINT="sagemaker_chat/llama-3-2-1b-instruct-blog-demo"
    ```

### Core Deployment

1. Deploy Hub stack:
    ```bash
    ./deployHubStack.sh
    ```
   This script 
   1. Creates an ECR Repository
   2. Builds a docker image with the LLM Gateway, and pushes to the ECR repository
   3. Deploys resources in the Hub Stack - ALB, ECS cluster that runs the LLM Gateway service, Amazon Cognito user pool, DynamoDB table for the tenant mappings, and other resources in the hub account.

    ![Hub stack deployment](./img/core-deploy-hub-stack.png)

2. Deploy Spoke stack:
    ```bash
    ./deploySpokeStack.sh
    ```
   This script deploys resources in the Spoke Stack - An EC2 instance that mimicks a client application will be used send requests, private subnets to host the EC2 instance and other resources.
    ![Spoke stack deployment](./img/core-deploy-spoke-stack.png)

3. Connect Hub and Spoke VPCs:
    ```bash
    ./configureCrossVPCConnectivity.sh
    ```
    The hub stack created in Step 1, created a resource configuration, and shared it as a "resource" in AWS Resource Access Manager in hub account with the spoke account.

    This script 
    1. Accepts the RAM share invitation in the spoke account
    2. Creates a resource VPC endpoint (powered by AWS PrivateLink) in the spoke account that points to the resource gateway in the hub account which points to LLM Gateway via an ALB.

    ![Hub stack RAM share](./img/core-ram-share-hub-stack.png)
    ![Spoke Resource VPC Endpoint point to Hub's resource gateway](./img/core-ram-resource-vpce-spoke.png)

4. Setup user for validation

    ```bash
    ./createCognitoUser.sh
    ./addCognitoKeys.sh
    ./addTenantMapping.sh
    ```
    These scripts setup resources in the hub account that will be used to validate the private cross-account connectivity to the LLM Gateway
    1. Creates a user for tenant1 (script contains a hardcoded user-name and password)
    2. Downloads the Cognito public keys and stores them in a SSM parameter store
    3. Creates a tenant mapping table which maps a tenant to a cross-account role, and a default model_id.

    ![Cognito custom attributes for tenant1](./img/core-tenant1-user-cognito.png)
    ![Mapping for tenant1](./img/core-tenant1-user-dynamodb.png)

### Validation
In this section we validate connectivity from an EC2 instance (representing a client application) in the spoke account to a Bedrock model in the spoke account.

1. Extract user's ID token to validate connectivity across VPCs.
    
    ```bash
    ./extractValuesforCurlRequest_tenant1.sh
    ```
    This script
    1. Authenticates the user against the IDP (Cognito) and extracts the Id token.
    2. Extracts the Resource VPCE DNS name
    3. Extracts the SSM Session Manager URL that will be used to connect to the EC2 instance in the spoke account.
    4. Prints the 2 variables, and the URL to the output so they can be used in the next step.

    ![Setting up variables for connectivity testing](./img/core-connectivity-validation-setup.png)

2. Validate connectivity

    1. Navigate to the AWS console for the spoke account
    2. Launch the SSM Session Manager using the URL from the previous step 
    3. Paste the 2 variables from the previous step into the session
    4. Submit a request to the resource VPC endpoint. This VPC endpoint is connected to the Resource Gateway in the hub account. The Resource Gateway points to the DNS of the ALB, which points the ECS task running the LLM Gateway

    ![Validating connectivity](./img/core-connectivity-validation-review.png)


### Optional Steps
In this section, we provide optional instructions to deploy this architecture to a second spoke account for another tenant. Make sure you have reviewed the pre-requistes for these optional steps before proceeding

#### 1. Adding a Second Tenant

1. Update `setenv.sh` with second spoke account details

    ```bash
    #!/bin/bash
    …..
    ..
    ######Variables for optional steps######
    SPOKE2_PROFILE="spoke2-account"
    SPOKE2_STACK_NAME="PVLink-GenAI-Spoke2-Stack"
    TENANT2_SM_INFERENCE_ENDPOINT="sagemaker_chat/llama-3-2-1b-instruct-blog-demo"
    ```

    Note: "sagemaker_chat" prefix is used to convey to the LiteLLM SDK to use the messages api. Retain the "sagemaker_chat" prefix even if changing the endpoint name.

2. Deploy resources in the spoke2 account for tenant2

    ```bash
    cd optional
    ./deployTenant2Stack.sh
    ```
    This script 
    1. Deploys various VPC resources in the Spoke2 Stack including an instance of a SageMaker notebook. We will use the notebook to deploy a model from the SageMaker jumpstart to a SageMaker endpoint in this tenant account.
    ![Spoke2 stack deployment](./img/optional-deploy-spoke2-stack.png)

3. Connect Hub and Spoke2 VPCs:
    ```bash
    ./configureCrossVPCConnectivityTenant2.sh
    ```
    The hub stack created in Step 1, created a resource configuration
    This script 
    1. Creates a new "association" for the resource configuration in the hub stack. The principal for this association is the Spoke2 account.
    2. Accepts the RAM share association invitation in the spoke2 account
    3. Creates a resource VPC endpoint (powered by AWS PrivateLink) in the spoke2 account that points to the resource gateway in the hub account which points to LLM Gateway via an ALB.

    ![Hub RAM share association](./img/optional-ram-share-hub-stack.png)
    ![Spoke2 RAM share association](./img/optional-ram-share-spoke2-stack.png)

3. Setup user for validation

    ```bash
    ./createCognitoUserT2.sh
    ./addTenantMappingT2.sh
    ```
    These scripts setup resources in the hub account that will be used to validate the private cross-account connectivity to the LLM Gateway for Tenant2
    1. Creates a user for tenant2
    2. Creates a tenant mapping table which maps a tenant2 to a cross-account role, and a default model_id.
    
4. Deploy llama-3-2-1b-instruct model
    1. Navigate to the AWS management console for Spoke2 account. Navigate to  Amazon SageMaker AI > Notebooks, open hub-spoke-private-link\scripts\optional\deployModel.ipynb notebook.
    ![Notebook execution](./img/optional-tenant2-notebook.png)
    2. Update the code to set the EULA to "True"
    ![Notebook execution](./img/optional-tenant2-eula.png)
    3. Run each cells in the notebook to deploy the model. DO NOT yet run the last cell, as it deletes the model and other SageMaker resources. The model deployment takes about 10 minutes to complete.
    ![SageMaker Model deployment](./img/optional-model-deployment.png)

4. 
### Validation for optional steps
In this section we validate connectivity from an EC2 instance (representing a client application) in the spoke account to a Bedrock model in the spoke account.

1. Extract user's ID token to validate connectivity across VPCs.
    
    ```bash
    ./extractValuesforCurlRequest_tenant2.sh
    ```
    This script
    1. Authenticates the user against the IDP (Cognito) and extracts the Id token.
    2. Extracts the Resource VPCE DNS name
    3. Prints the 2 variables, so they can be used in the next step.

    ![Setting up variables for connectivity testing](./img/core-connectivity-validation-setup.png)

2. Validate connectivity
    For validating the connectivity in the earlier section, we used an EC2 instance in the private subnet to send curl requests to the VPC endpoint. In this section we show another option where we use a private cloudshell environment to send the curl request.

    1. Navigate to the AWS console for the spoke2 account
    2. Create a private cloudshell environment using the VPC created in this stack - 'Tenant2-VPC', a private subnet, and the VPC endpoint security group.
    ![Create private cloudshell](./img/optional-tenant2-cloudshell-create.png)
    3. Paste the 2 variables from the previous step into the session
    4. Submit a request to the resource VPC endpoint. This VPC endpoint is connected to the Resource Gateway in the hub account. The Resource Gateway points to the DNS of the ALB, which points the ECS task running the LLM Gateway

    ![Validating connectivity](./img/optional-tenant2-cloudshell-validate.png)

## Cleanup

1. For optional resources:

    1. Delete the CloudShell private VPC environment created earlier
    2. Run cleanup script

    ```bash
    cd genai-secure-patterns/hub-spoke-transit-private-link/scripts/optional
    ./cleanupOptionalStack.sh
    ```
    This script 
    1. Deletes the SageMaker resources created
    2. Deletes the VPC resource endpoint created
    3. Deletes the Spoke2 cloudformation stack

2. For main stack:

    ```bash   
    cd genai-secure-patterns/hub-spoke-transit-private-link/scripts
    ./cleanup.sh
   ```