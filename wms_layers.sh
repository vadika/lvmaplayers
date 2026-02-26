#!/bin/bash

# WMTS Layer Fetcher Script
# This script fetches WMTS capabilities and extracts layer information

# Default WMTS URL
DEFAULT_WMTS_URL="https://lvmgeoproxy01.lvm.lv/wmts_b6948e305fb9446985a41b2aee54e07d/wmts"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Function to print colored output
print_color() {
    color=$1
    message=$2
    echo -e "${color}${message}${NC}"
}

# Function to check if required commands are available
check_requirements() {
    local missing_tools=()
    
    for tool in curl xmllint; do
        if ! command -v $tool &> /dev/null; then
            missing_tools+=($tool)
        fi
    done
    
    if [ ${#missing_tools[@]} -ne 0 ]; then
        print_color $RED "Error: Missing required tools: ${missing_tools[*]}"
        print_color $YELLOW "Please install them using your package manager:"
        print_color $YELLOW "  Ubuntu/Debian: sudo apt-get install curl libxml2-utils"
        print_color $YELLOW "  CentOS/RHEL: sudo yum install curl libxml2"
        print_color $YELLOW "  macOS: brew install curl libxml2"
        exit 1
    fi
}

# Function to fetch capabilities
fetch_capabilities() {
    local url=$1
    local output_file=$2
    
    print_color $BLUE "Fetching WMTS capabilities from: $url"
    
    # Construct GetCapabilities URL
    capabilities_url="${url}?service=WMTS&request=GetCapabilities&version=1.0.0"
    
    # Fetch with curl (with longer timeout and follow redirects)
    if curl -L -s -f -m 60 -o "$output_file" "$capabilities_url"; then
        print_color $GREEN "✓ Successfully downloaded capabilities to: $output_file"
        
        # Verify the download is complete
        if grep -q "</Capabilities>" "$output_file"; then
            print_color $GREEN "✓ XML document appears complete"
        else
            print_color $YELLOW "⚠ Warning: XML document may be incomplete"
        fi
        
        return 0
    else
        print_color $RED "✗ Failed to fetch capabilities"
        return 1
    fi
}

# Function to extract layers from XML
extract_layers() {
    local xml_file=$1
    
    print_color $BLUE "\nExtracting layer information..."
    
    # Check if file exists
    if [ ! -f "$xml_file" ]; then
        print_color $RED "Error: File $xml_file not found"
        return 1
    fi
    
    # Check file size
    file_size=$(stat -f%z "$xml_file" 2>/dev/null || stat -c%s "$xml_file" 2>/dev/null)
    print_color $BLUE "Capabilities file size: $file_size bytes"
    
    # Try different Layer element patterns
    layer_count=$(xmllint --xpath "count(//*[local-name()='Layer'])" "$xml_file" 2>/dev/null)
    
    if [ -z "$layer_count" ] || [ "$layer_count" -eq 0 ]; then
        # Try with namespace prefix
        layer_count=$(xmllint --xpath "count(//wmts:Layer)" "$xml_file" 2>/dev/null)
    fi
    
    if [ -z "$layer_count" ] || [ "$layer_count" -eq 0 ]; then
        print_color $YELLOW "No layers found in the capabilities document"
        print_color $YELLOW "This might be because:"
        print_color $YELLOW "  1. The XML file is incomplete or truncated"
        print_color $YELLOW "  2. The layers are defined with a different namespace"
        print_color $YELLOW "  3. The WMTS service has no public layers"
        
        # Show what we can find
        print_color $BLUE "\nDebugging information:"
        echo "Service Title: $(xmllint --xpath "string(//*[local-name()='ServiceIdentification']/*[local-name()='Title'])" "$xml_file" 2>/dev/null)"
        echo "Service Provider: $(xmllint --xpath "string(//*[local-name()='ServiceProvider']/*[local-name()='ProviderName'])" "$xml_file" 2>/dev/null)"
        
        # Check if file appears truncated
        if ! grep -q "</Capabilities>" "$xml_file"; then
            print_color $RED "\nWarning: The XML file appears to be truncated (missing closing </Capabilities> tag)"
            print_color $YELLOW "Try downloading the file again with a longer timeout:"
            print_color $YELLOW "  curl -m 60 -o $xml_file \"${wmts_url}?service=WMTS&request=GetCapabilities&version=1.0.0\""
        fi
        
        return 1
    fi
    
    print_color $GREEN "\nFound $layer_count layer(s):\n"
    
    # Extract information for each layer
    for i in $(seq 1 $layer_count); do
        print_color $YELLOW "Layer $i:"
        
        # Extract layer identifier
        identifier=$(xmllint --xpath "string((//*[local-name()='Layer'])[$i]/*[local-name()='Identifier'])" "$xml_file" 2>/dev/null)
        echo "  Identifier: $identifier"
        
        # Extract layer title
        title=$(xmllint --xpath "string((//*[local-name()='Layer'])[$i]/*[local-name()='Title'])" "$xml_file" 2>/dev/null)
        echo "  Title: $title"
        
        # Extract formats
        echo "  Formats:"
        xmllint --xpath "(//*[local-name()='Layer'])[$i]/*[local-name()='Format']/text()" "$xml_file" 2>/dev/null | while read -r format; do
            echo "    - $format"
        done
        
        # Extract TileMatrixSets
        echo "  TileMatrixSets:"
        xmllint --xpath "(//*[local-name()='Layer'])[$i]/*[local-name()='TileMatrixSetLink']/*[local-name()='TileMatrixSet']/text()" "$xml_file" 2>/dev/null | while read -r tms; do
            echo "    - $tms"
        done
        
        # Extract ResourceURL template
        echo "  Resource URLs:"
        xmllint --xpath "(//*[local-name()='Layer'])[$i]/*[local-name()='ResourceURL']/@template" "$xml_file" 2>/dev/null | sed 's/template="//g' | sed 's/"//g' | while read -r url; do
            echo "    - $url"
        done
        
        echo ""
    done
}

# Function to generate example tile URLs
generate_tile_urls() {
    local xml_file=$1
    local layer_id=$2
    
    if [ -z "$layer_id" ]; then
        print_color $YELLOW "\nTo generate tile URLs for a specific layer, run:"
        print_color $YELLOW "  $0 -g <layer_identifier>"
        return
    fi
    
    print_color $BLUE "\nGenerating example tile URLs for layer: $layer_id"
    
    # Find the layer with matching identifier
    layer_num=$(xmllint --xpath "count(//Layer[Identifier='$layer_id' or ows:Identifier='$layer_id']/preceding-sibling::Layer)+1" "$xml_file" 2>/dev/null)
    
    if [ -z "$layer_num" ] || [ "$layer_num" -eq 0 ]; then
        print_color $RED "Layer with identifier '$layer_id' not found"
        return 1
    fi
    
    # Extract ResourceURL template
    template=$(xmllint --xpath "string((//Layer)[$layer_num]/ResourceURL/@template)" "$xml_file" 2>/dev/null)
    
    if [ -z "$template" ]; then
        print_color $YELLOW "No ResourceURL template found for this layer"
        return 1
    fi
    
    # Extract default style
    style=$(xmllint --xpath "string((//Layer)[$layer_num]/Style[@isDefault='true']/ows:Identifier)" "$xml_file" 2>/dev/null)
    if [ -z "$style" ]; then
        style=$(xmllint --xpath "string((//Layer)[$layer_num]/Style[1]/Identifier)" "$xml_file" 2>/dev/null)
    fi
    [ -z "$style" ] && style="default"
    
    # Extract first TileMatrixSet
    tms=$(xmllint --xpath "string((//Layer)[$layer_num]/TileMatrixSetLink[1]/TileMatrixSet)" "$xml_file" 2>/dev/null)
    [ -z "$tms" ] && tms="EPSG:3857"
    
    print_color $GREEN "\nExample tile URLs:"
    
    # Generate example URLs for different zoom levels
    for zoom in 5 10 15; do
        # Calculate example tile coordinates
        tile_count=$((2**zoom))
        mid_tile=$((tile_count/2))
        
        # Replace placeholders in template
        url=$(echo "$template" | sed "s/{Style}/$style/g" | sed "s/{TileMatrixSet}/$tms/g" | sed "s/{TileMatrix}/$zoom/g" | sed "s/{TileRow}/$mid_tile/g" | sed "s/{TileCol}/$mid_tile/g")
        
        echo "  Zoom $zoom: $url"
    done
}

# Function to save layer info to JSON
save_to_json() {
    local xml_file=$1
    local json_file=$2
    
    print_color $BLUE "\nSaving layer information to JSON..."
    
    # Start JSON
    echo "[" > "$json_file"
    
    layer_count=$(xmllint --xpath "count(//Layer)" "$xml_file" 2>/dev/null)
    
    for i in $(seq 1 $layer_count); do
        # Extract layer information
        identifier=$(xmllint --xpath "string((//Layer)[$i]/Identifier)" "$xml_file" 2>/dev/null)
        title=$(xmllint --xpath "string((//Layer)[$i]/Title)" "$xml_file" 2>/dev/null)
        
        # Start layer object
        echo "  {" >> "$json_file"
        echo "    \"identifier\": \"$identifier\"," >> "$json_file"
        echo "    \"title\": \"$title\"," >> "$json_file"
        
        # Add formats
        echo "    \"formats\": [" >> "$json_file"
        xmllint --xpath "(//Layer)[$i]/Format/text()" "$xml_file" 2>/dev/null | while read -r format; do
            echo "      \"$format\"," >> "$json_file"
        done | sed '$ s/,$//' >> "$json_file"
        echo "    ]," >> "$json_file"
        
        # Add TileMatrixSets
        echo "    \"tileMatrixSets\": [" >> "$json_file"
        xmllint --xpath "(//Layer)[$i]/TileMatrixSetLink/TileMatrixSet/text()" "$xml_file" 2>/dev/null | while read -r tms; do
            echo "      \"$tms\"," >> "$json_file"
        done | sed '$ s/,$//' >> "$json_file"
        echo "    ]" >> "$json_file"
        
        # Close layer object
        if [ $i -lt $layer_count ]; then
            echo "  }," >> "$json_file"
        else
            echo "  }" >> "$json_file"
        fi
    done
    
    # Close JSON
    echo "]" >> "$json_file"
    
    print_color $GREEN "✓ Layer information saved to: $json_file"
}

# Main function
main() {
    local wmts_url="$DEFAULT_WMTS_URL"
    local output_file="wmts_capabilities.xml"
    local json_output=""
    local generate_urls=""
    local show_help=false
    
    # Parse command line arguments
    while [[ $# -gt 0 ]]; do
        case $1 in
            -u|--url)
                wmts_url="$2"
                shift 2
                ;;
            -o|--output)
                output_file="$2"
                shift 2
                ;;
            -j|--json)
                json_output="$2"
                shift 2
                ;;
            -g|--generate-urls)
                generate_urls="$2"
                shift 2
                ;;
            -h|--help)
                show_help=true
                shift
                ;;
            *)
                print_color $RED "Unknown option: $1"
                show_help=true
                shift
                ;;
        esac
    done
    
    # Show help if requested
    if [ "$show_help" = true ]; then
        cat << EOF
WMTS Layer Fetcher Script

Usage: $0 [OPTIONS]

Options:
  -u, --url <URL>           WMTS service URL (default: $DEFAULT_WMTS_URL)
  -o, --output <FILE>       Output XML file (default: wmts_capabilities.xml)
  -j, --json <FILE>         Save layer information as JSON
  -g, --generate-urls <ID>  Generate example tile URLs for a specific layer
  -h, --help               Show this help message

Examples:
  # Fetch capabilities and list layers
  $0

  # Use custom WMTS URL
  $0 -u "https://example.com/wmts"

  # Save capabilities to custom file
  $0 -o my_capabilities.xml

  # Save layer info as JSON
  $0 -j layers.json

  # Generate tile URLs for specific layer
  $0 -g "LAYER_IDENTIFIER"

EOF
        exit 0
    fi
    
    # Check requirements
    check_requirements
    
    # Print header
    print_color $GREEN "\n=============================="
    print_color $GREEN "   WMTS Layer Fetcher"
    print_color $GREEN "==============================\n"
    
    # Fetch capabilities if file doesn't exist or if we're using a custom URL
    if [ ! -f "$output_file" ] || [ "$wmts_url" != "$DEFAULT_WMTS_URL" ]; then
        if ! fetch_capabilities "$wmts_url" "$output_file"; then
            exit 1
        fi
    else
        print_color $YELLOW "Using existing capabilities file: $output_file"
    fi
    
    # Extract and display layers
    extract_layers "$output_file"
    
    # Generate tile URLs if requested
    if [ -n "$generate_urls" ]; then
        generate_tile_urls "$output_file" "$generate_urls"
    fi
    
    # Save to JSON if requested
    if [ -n "$json_output" ]; then
        save_to_json "$output_file" "$json_output"
    fi
    
    print_color $GREEN "\n✓ Done!"
}

# Run main function
main "$@"

