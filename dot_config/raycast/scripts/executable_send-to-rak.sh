#!/bin/bash

# @raycast.schemaVersion 1
# @raycast.title Send to Rak Premium
# @raycast.mode compact

# @raycast.icon 🦀
# @raycast.packageName Personal
# @raycast.argument1 { "type": "text", "placeholder": "optional caption", "optional": true }

# Documentation:
# @raycast.description Send the clipboard image to the Rak Premium WhatsApp group, with an optional caption.
# @raycast.author Grzegorz Zalewski
# @raycast.authorURL https://raycast.com/zalewskigrzegorz

note="${1:-}"
if [ -n "$note" ]; then
  exec /opt/homebrew/bin/nu -c "wa-meme --note '${note//\'/\'\\\'\'}'"
else
  exec /opt/homebrew/bin/nu -c "wa-meme"
fi
