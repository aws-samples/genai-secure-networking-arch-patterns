#!/bin/bash

# Set the profile names
SPOKE_PROFILE="spoke-account"
HUB_PROFILE="hub-account"

# Set the stack names
SPOKE_STACK_NAME="TGW-GenAI-Spoke-Stack"
HUB_STACK_NAME="TGW-GenAI-Hub-Stack"

# Set the parameter values
SPOKE_ACCOUNT_NUMBER="053934963435"
HUB_ACCOUNT_NUMBER="986112483391"
KEY_PAIR_NAME="2025_v1"
TENANT1_MODEL="amazon.titan-text-lite-v1"

######Variables for optional steps######
SPOKE2_PROFILE="spoke2-account"
SPOKE2_STACK_NAME="TGW-GenAI-Spoke2-Stack"
SPOKE2_ACCOUNT_NUMBER="882641078759"
HUB_OPTIONAL_STACK_NAME="TGW-GenAI-Hub-Optional-Stack"
TENANT2_MODEL="anthropic.claude-3-haiku-20240307-v1:0"