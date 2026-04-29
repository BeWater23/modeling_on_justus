#!/bin/bash

for i in *.sdf; do
    obabel -isdf "$i" -oxyz "${i%.*}-.xyz" -m
done