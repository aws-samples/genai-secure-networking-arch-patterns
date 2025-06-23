#!/bin/bash

# Clean up previous build
rm -rf python
rm -f jwt_lambda_layer.zip

# Create layer structure
mkdir -p python

# Install dependencies
pip install -r requirements.txt -t python/

# Create zip file
zip -r jwt_lambda_layer.zip python/

# Clean up
rm -rf python

echo "Layer created: jwt_lambda_layer.zip"