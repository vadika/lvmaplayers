#!/bin/bash

# WMTS XML Inspector - Debug script to examine WMTS capabilities structure

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# Default URL
DEFAULT_URL="https://lvmgeoproxy01.lvm.lv/wmts_b6948e305fb9446985a41b2aee54e07d/wmts"

print_color() {
    echo -e "${!1}${2}${NC}"
}

# Check if xmllint is available
if ! command -v xmllint &> /dev/null; then
    print_color RED "Error: xmllint is required but not installed"
    exit 1
fi

# Get URL from argument or use default
URL="${1:-$DEFAULT_URL}"
OUTPUT_FILE="wmts_capabilities_debug.xml"

print_color GREEN "WMTS XML Inspector"
print_color GREEN "=================="
echo

# Download the file
print_color BLUE "Downloading WMTS capabilities..."
CAPS_URL="${URL}?service=WMTS&request=GetCapabilities&version=1.0.0"
echo "URL: $CAPS_URL"

if curl -L -s -m 60 -o "$OUTPUT_FILE" "$CAPS_URL"; then
    print_color GREEN "✓ Download complete"
else
    print_color RED "✗ Download failed"
    exit 1
fi

# Check file info
echo
print_color BLUE "File Information:"
echo "Size: $(ls -lh "$OUTPUT_FILE" | awk '{print $5}')"
echo "Lines: $(wc -l < "$OUTPUT_FILE")"

# Check if file is complete
echo
print_color BLUE "XML Completeness Check:"
if grep -q "<?xml" "$OUTPUT_FILE"; then
    echo "✓ XML declaration found"
else
    echo "✗ XML declaration missing"
fi

if grep -q "</Capabilities>" "$OUTPUT_FILE"; then
    echo "✓ Closing </Capabilities> tag found"
else
    echo "✗ Closing </Capabilities> tag missing - file may be truncated"
fi

# Find all unique element names
echo
print_color BLUE "All unique XML elements in the document:"
xmllint --format "$OUTPUT_FILE" 2>/dev/null | grep -o '<[^/>]*>' | sort -u | head -20

# Look for Layer elements with different approaches
echo
print_color BLUE "Searching for Layer elements..."

# Method 1: Direct search
count1=$(xmllint --xpath "count(//Layer)" "$OUTPUT_FILE" 2>/dev/null)
echo "Method 1 (//Layer): $count1 layers found"

# Method 2: With local-name
count2=$(xmllint --xpath "count(//*[local-name()='Layer'])" "$OUTPUT_FILE" 2>/dev/null)
echo "Method 2 (local-name='Layer'): $count2 layers found"

# Method 3: With namespace
count3=$(xmllint --xpath "count(//wmts:Layer)" "$OUTPUT_FILE" 2>/dev/null)
echo "Method 3 (wmts:Layer): $count3 layers found"

# Method 4: Case insensitive grep
count4=$(grep -i "<layer" "$OUTPUT_FILE" | wc -l)
echo "Method 4 (grep -i): $count4 potential layer elements"

# Show where layers might be in the file
echo
print_color BLUE "Searching for 'Layer' in the XML (case insensitive):"
grep -n -i "layer" "$OUTPUT_FILE" | head -10

# Extract service information
echo
print_color BLUE "Service Information:"
echo "Title: $(xmllint --xpath "string(//*[local-name()='ServiceIdentification']/*[local-name()='Title'])" "$OUTPUT_FILE" 2>/dev/null)"
echo "Provider: $(xmllint --xpath "string(//*[local-name()='ServiceProvider']/*[local-name()='ProviderName'])" "$OUTPUT_FILE" 2>/dev/null)"

# Show last 20 lines to see if file is truncated
echo
print_color BLUE "Last 20 lines of the file:"
tail -20 "$OUTPUT_FILE"

# Save a pretty-printed version
if xmllint --format "$OUTPUT_FILE" > "${OUTPUT_FILE%.xml}_formatted.xml" 2>/dev/null; then
    echo
    print_color GREEN "✓ Pretty-printed version saved as: ${OUTPUT_FILE%.xml}_formatted.xml"
fi

echo
print_color YELLOW "Debug file saved as: $OUTPUT_FILE"
print_color YELLOW "If layers are present but not being detected, please share the full XML file."
