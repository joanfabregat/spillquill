"""Joins the encoders of several lengths into one package that stores the shared weights once.

    python combine.py FOLDER fp16|int8 OUTPUT.mlpackage SECONDS...
"""

import sys
from pathlib import Path

import coremltools as ct

folder, kind, output, *lengths = sys.argv[1:]
descriptor = ct.utils.MultiFunctionDescriptor()
for seconds in lengths:
    descriptor.add_function(str(Path(folder) / f"{kind}_{seconds}.mlpackage"), "main", f"s{seconds}")
descriptor.default_function_name = f"s{lengths[0]}"
ct.utils.save_multifunction(descriptor, output)
size = sum(file.stat().st_size for file in Path(output).rglob("*") if file.is_file())
print(output, round(size / 1e6), "MB")
