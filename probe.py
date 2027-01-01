import base64
import json
import os
import subprocess
import sys
import uuid

helper = os.path.abspath(sys.argv[1])
account = "com.example.native-capability-test.item-" + str(uuid.uuid4())


def call(operation, value=None):
    request = {"op": operation, "account": account}
    if value is not None:
        request["value_b64"] = base64.b64encode(value).decode("ascii")
    result = subprocess.run([helper], input=json.dumps(request).encode(),
                            stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                            timeout=8, check=False)
    if result.returncode:
        raise RuntimeError("native helper failed: " + result.stdout.decode("utf-8", "replace")[:200])
    return json.loads(result.stdout)


try:
    first = uuid.uuid4().bytes
    second = uuid.uuid4().bytes
    call("set", first)
    if base64.b64decode(call("get")["value_b64"]) != first:
        raise RuntimeError("native read after create did not match")
    call("set", second)
    if base64.b64decode(call("get")["value_b64"]) != second:
        raise RuntimeError("native update did not persist")
    existing = call("get")
    if base64.b64decode(existing["value_b64"]) != second:
        raise RuntimeError("repeat setup changed identity")
    call("delete")
    if call("get").get("found") is not False:
        raise RuntimeError("native delete did not persist")
finally:
    call("delete")
print("SYNTHETIC_PYTHON_SWIFT_KEYCHAIN_PASS arch=" + os.uname().machine)
