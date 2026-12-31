import os

p = os.path.join(os.path.dirname(os.path.abspath(__file__)), "build_all.sh")
s = open(p, encoding="utf-8").read()

old = 'while IFS= read -r a; do [ -n "$a" ] && SD_FORCE+=("-Wl,-force_load,$a"); done < <(find "$WORK/build-sd" -name \'*.a\' | sort)'
new = (
    'SD_EXTRA=()\n'
    'while IFS= read -r a; do\n'
    '  [ -z "$a" ] && continue\n'
    '  case "$(basename "$a")" in\n'
    '    libstable-diffusion.a|libggml*.a) SD_FORCE+=("-Wl,-force_load,$a") ;;\n'
    '    *) SD_EXTRA+=("$a") ;;\n'
    '  esac\n'
    'done < <(find "$WORK/build-sd" -name \'*.a\' | sort)'
)

assert s.count(old) == 1, "SD loop not unique"
s = s.replace(old, new)

old2 = '"${SD_FORCE[@]}"'
new2 = '"${SD_FORCE[@]}" \\\n  "${SD_EXTRA[@]}"'
assert s.count(old2) == 1, "SD_FORCE ref not unique"
s = s.replace(old2, new2)

# Fix hidden ObjC class symbols in framework bridges: export list cannot export hidden symbols.
old_vis = "-fvisibility=hidden"
assert s.count(old_vis) >= 2, "visibility flag occurrences too few"
s = s.replace(old_vis, "-fvisibility=default")

open(p, "w", encoding="utf-8").write(s)
print("patched OK")
