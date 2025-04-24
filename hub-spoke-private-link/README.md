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
- Access to deploy `Meta Llama 3.2 1B Instruct` model from SageMaker JumpStart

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

    ![Cognito custom attributes for tenant1](./img/core-tenant1-user-cognito)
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
    TENANT2_SM_INFERENCE_ENDPOINT="sagemaker_chat/llama-3-2-1b-instruct-endpoint"
    ```


# LLM Proxy VPC Endpoint Implementation
This solution demonstrates how to implement a private centralized proxy for LLM invocations in a multi-account AWS environment to achieve increased security and scalability. These are just high level steps. See accompanying blog [here](aws.link.com)[TODO Update link] for detailed instructions on deployment. 

![image](images/architecture.png)

## Deployment Steps
To deploy the solution, follow the steps below

### Initial Setup/Prerequisites
To deploy the solution, these are the prerequisites that should be installed on your workstation

* AWS CLI - See here for installation instructions
* Docker - Refer to Get Docker for additional guidance
* Types of AWS Accounts:
    * Hub Account - The Centralized account that will host the LLM Proxy and all its related core resources 
    * Tenant Account - The account that hosts the GenAI Application that wants to connect to an FM on Bedrock through the LLM Proxy, the Bedrock quotas of this account will be used for the model invocation 

### Build Docker image and store in image repository
1. Create ECR Repository

    `HUB_ECR_URI=$(aws ecr create-repository --repository-name llm-proxy --query 'repository.repositoryUri' --output text)`

2. Build Docker image and push image to ECR

    `bash scripts/build_container.sh $HUB_ECR_URI`

### Deploy CloudFormation Templates 

1. Launch Hub resources template

    `bash scripts/create_hub_resources.sh $HUB_ECR_URI`


2. Launch tenant resources template

    `bash scripts/create_tenant_resources.sh`