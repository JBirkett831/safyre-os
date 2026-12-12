#!/usr/bin/env python3
"""kiwi-resolve.py DESCRIPTION.xml: print the description with kiwi's
<include from="this://./FILE"/> elements replaced by the children of FILE's
root element (what kiwi's include step does), recursively. Test helper."""
import sys, os
import xml.etree.ElementTree as ET

def expand(root, base):
    for parent in list(root.iter()):
        for i, child in reversed(list(enumerate(list(parent)))):
            if child.tag == "include":
                src = child.get("from")
                assert src.startswith("this://"), src
                path = os.path.normpath(os.path.join(base, src[len("this://"):]))
                inc = ET.parse(path).getroot()
                expand(inc, os.path.dirname(path))
                parent.remove(child)
                for j, c in enumerate(list(inc)):
                    parent.insert(i + j, c)

path = sys.argv[1]
tree = ET.parse(path)
expand(tree.getroot(), os.path.dirname(os.path.abspath(path)))
print(ET.tostring(tree.getroot(), encoding="unicode"))
