#!/bin/bash

# Set the profile names
SPOKE_PROFILE="spoke-account"
HUB_PROFILE="hub-account"

# Set the stack names
SPOKE_STACK_NAME="PVLink-GenAI-Spoke-Stack"
HUB_STACK_NAME="PVLink-GenAI-Hub-Stack"

# Set the parameter values
SPOKE_ACCOUNT_NUMBER="053934963435"
HUB_ACCOUNT_NUMBER="986112483391"
TENANT1_MODEL="bedrock/anthropic.claude-3-sonnet-20240229-v1:0"

######Variables for optional steps######
SPOKE2_PROFILE="spoke2-account"
SPOKE2_STACK_NAME="PVLink-GenAI-Spoke2-Stack"
TENANT2_MODEL="sagemaker_chat/jumpstart-dft-llama-3-2-1b-instruct-20250320-023845"
