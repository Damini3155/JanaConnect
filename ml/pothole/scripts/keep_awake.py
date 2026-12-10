"""Keep Windows (and the display) awake until a given process exits.

On laptops with Modern Standby, the machine goes into standby as soon as the
screen turns off from inactivity, and training slows to a crawl. This helper
asks Windows to keep the system and display on, then waits for the training
process to end. The request is released automatically when this helper exits.
Your power settings are not changed.

Usage:  python keep_awake.py <training_pid>
"""
import ctypes
import sys

ES_CONTINUOUS, ES_SYSTEM_REQUIRED, ES_DISPLAY_REQUIRED = 0x80000000, 0x00000001, 0x00000002
SYNCHRONIZE, INFINITE = 0x00100000, 0xFFFFFFFF


def main():
    pid = int(sys.argv[1])
    k = ctypes.windll.kernel32
    k.SetThreadExecutionState(ES_CONTINUOUS | ES_SYSTEM_REQUIRED | ES_DISPLAY_REQUIRED)
    handle = k.OpenProcess(SYNCHRONIZE, False, pid)
    if not handle:
        sys.exit(f"process {pid} not found")
    k.WaitForSingleObject(handle, INFINITE)
    k.CloseHandle(handle)


if __name__ == "__main__":
    main()
