# Scale generative AI use cases, Part 1: Multi-tenant Hub and spoke architecture using AWS Transit Gateway

This repository contains the implementation code and deployment instructions for the architecture described in the AWS blog post series "Scale generative AI use cases with Hub and spoke architecture". Specifically, this folder corresponds to Part 1 of the series, which focuses on using AWS Transit Gateway for cross-account interoperability.


![Hub and Spoke Architecture](./img/GenAI-Arch-Patterns-Hub-and-Spoke-TGW-Part1.png)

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

As organizations scale their generative AI use cases across teams, lines of business, and SaaS consumers, they face challenges in abstracting and reusing common concerns such as multi-tenancy, isolation, authentication, authorization, secure networking, and more. This project demonstrates a hub and spoke architecture pattern that addresses these challenges, providing a scalable and secure foundation for deploying generative AI systems across multiple accounts.

The architecture showcased here features:

- A centralized hub account for platform abstractions and shared services
- Tenant-specific spoke accounts for isolated workloads
- AWS Transit Gateway for secure cross-account(VPC) connectivity
- Integration with Amazon Bedrock for accessing large language models (LLMs)
- Multi-tenant support with secure routing based on user authorization

Refer to the blog post for architecture overview and design considerations.

## Prerequisites

### For Core Deployment
- Two AWS accounts: one hub account and one spoke account
- AWS CLI installed and configured
- Access to the `amazon.titan-text-lite-v1` model in the spoke account
- An existing Amazon EC2 key pair

### For Optional Deployment
The steps in the optional deployment demonstrate the process of onboarding new tenants
- A third AWS account (for the second tenant)
- Access to the `anthropic.claude-3-haiku-20240307-v1:0` model in the third account

## Deployment Steps

### Initial Setup
To deploy the solution, these are the prerequisites that should be installed on your workstation

1. Set up AWS CLI profiles for "hub-account" and "spoke-account"
2. Clone the repository:

   ```bash
   git clone git@github.com:aws-samples/genai-secure-networking-arch-patterns.git
   cd genai-secure-patterns/hub-spoke-transit-gateway/scripts
   ```



3. Update `setenv.sh` with your account details and key pair name:

    ```bash
    #!/bin/bash

    # Set the profile names
    SPOKE_PROFILE="spoke-account"
    HUB_PROFILE="hub-account"

    # Set the stack names
    SPOKE_STACK_NAME="TGW-GenAI-Spoke-Stack"
    HUB_STACK_NAME="TGW-GenAI-Hub-Stack"

    # Set the parameter values
    # SPOKE_ACCOUNT_NUMBER="<spoke_account_number>"
    # HUB_ACCOUNT_NUMBER="<hub_account_number>"
    # KEY_PAIR_NAME="<key_pair>"
    TENANT1_MODEL="amazon.titan-text-lite-v1"
    ```

### Core Deployment

1. Deploy stacks:
    ```bash
    ./deployHubAndSpokeStacks.sh
    ```
   This script deploys the consumer and provider VPCs, Transit Gateway, ALB, Lambda function, Amazon Cognito user pool, and other resources in the hub account and spoke accounts.

    ![Hub stack deployment](./img/core-deploy-hub-stack.png)

    ![Spoke stack deployment](./img/core-deploy-spoke-stack.png)

2. Configure Hub-Spoke connectivity using Transit Gateway: 
 
    ```bash
    ./acceptResourceShare.sh
    ./createTGWAttachment.sh
    ./updateRoutesToTGW.sh
    ```
    These scripts accept the resource share invitation, create TGW attachments, and update routes to use the Transit Gateway.

3. Set up tenant mapping and authentication:
    ```bash
    ./addTenantMapping.sh
    ```
    This script creates tenant ID to spoke account mapping.
    
    ![Tenant1 mapping](./img/tenant1-mapping.png)

4. Store Cognito public keys in SSM Parameter store:
    ```bash
    ./addCognitoKeys.sh
    ```

    This script downloads and stores the Cognito JSON Web Key Set (JWKS) for [token validation](https://docs.aws.amazon.com/cognito/latest/developerguide/amazon-cognito-user-pools-using-tokens-verifying-a-jwt.html)

5. Create user in the Cognito userpool for tenant1:
    ```bash
    ./createCognitoUser.sh
    ```
    ![Customer user attribute Tenant Id](./img/user-attribute-tenantId.png)

### Validation
In this section we validate connectivity from a test application (from an EC2 instance representing a client application) in the hub account to the Bedrock model in the spoke account.

1. Extract user's ID token to validate connectivity across VPCs.
    
    ```bash
    ./extractValuesforCurlRequest_tenant1.sh
    ```
    This script
    1. Authenticates the user against the IDP (Cognito) and extracts the Id token.
    2. Extracts the ALB DNS name, Extracts the llm_uri from the DynamoDB table for that tenant and creates a url
    3. Extracts the SSM Session Manager URL that will be used to connect to the EC2 instance in the hub account.
    4. Prints the 2 variables, and the URL to the output so they can be used in the next step.

    ![Setting up variables for connectivity testing](./img/user1-validation-setup.png)

2. Validate connectivity

    1. Navigate to the AWS console for the hub account
    2. Launch the SSM Session Manager using the URL from the previous step 
    3. Paste the 2 variables from the previous step into the session
    4. Submit a request to the ALB endpoint. This endpoint points to the tenant specific target group.
    ```bash
    curl --location "$ALB_DNS" --header "Content-Type: application/json" --header "Authorization: Bearer $ID_TOKEN" --data '{ "What is Amazon SageMaker. Be concise."}' | python -m json.tool
    ```

    ![Validating connectivity](./img/user1-validation.png)


### Optional Steps
In this section, we provide optional instructions to deploy this architecture to a second spoke account for another tenant, and deploy an HTTPS listener for the ALB. Make sure you have reviewed the pre-requistes for these optional steps before proceeding

#### 1. Adding a Second Tenant

1. Update `setenv.sh` with second spoke account details

    ```bash
    #!/bin/bash
    …..
    ..
    SPOKE2_PROFILE="<spoke2_account_number>"
    SPOKE2_STACK_NAME="TGW-GenAI-Spoke2-Stack"
    SPOKE2_ACCOUNT_NUMBER="<spoke2_account_number>"
    HUB_OPTIONAL_STACK_NAME="TGW-GenAI-Hub-Optional-Stack"
    TENANT2_MODEL="anthropic.claude-3-haiku-20240307-v1:0"

    ```

2.	Change the directory to optional:

    ```bash
    cd genai-secure-networking-arch-patterns/hub-spoke-transit-gateway/scripts/optional
    ```

3.	Deploy the stack:
    ```bash
    ./deployStacks_tenant2.sh
    ```

    This script performs all the deployment and configurations using one single script as opposed to running multiple scripts, as described in the earlier resource deployment section. These steps include updating the mapping details for tenant2 in the DynamoDB table, as shown in the following screenshot.

    ![Tenants mapping](./img/tenant2-mapping.png)

4. Validate routing to the 2nd spoke account.
    Extract user's ID token to validate connectivity across VPCs.
    
    ```bash
    ./extractValuesforCurlRequest_tenant2.sh
    ```
    Repeat steps from the previous section to launch the SSM session manager, set ALB_DNS and ID_TOKEN variables
    ```bash
    curl --location "$ALB_DNS" --header "Content-Type: application/json" --header "Authorization: Bearer $ID_TOKEN" --data '{ "What is Amazon SageMaker. Be concise."}' | python -m json.tool
    ```
    
    ![Validation](./img/user2-validation.png)

In this section, we have demonstrated how the requests from users belonging to two different tenants are routed from a central hub account to two different spoke accounts.

## Cleanup

1. For optional resources:

    ```bash
    cd genai-secure-patterns/hub-spoke-transit-gateway/scripts/optional
    ./cleanupOptionalStack.sh
    ```
2. For main stack:

    ```bash   
    cd genai-secure-patterns/hub-spoke-transit-gateway/scripts
    ./cleanup.sh
    ```
   
