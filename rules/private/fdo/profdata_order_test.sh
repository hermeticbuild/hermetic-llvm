#!/usr/bin/env bash
# Replay the order subcommand without requiring a target-specific profile.
set -euo pipefail
cat > "$TEST_TMPDIR/profdata" <<'EOF'
#!/bin/sh
echo '# order'
echo '-[Example early]'
echo 'init'
echo '+[Example start]'
echo 'init'
EOF
chmod +x "$TEST_TMPDIR/profdata"
"$1" "$TEST_TMPDIR/profdata" ignored "$TEST_TMPDIR/order" _
diff -u - "$TEST_TMPDIR/order" <<'EOF'
-[Example early]
_init
+[Example start]
EOF
