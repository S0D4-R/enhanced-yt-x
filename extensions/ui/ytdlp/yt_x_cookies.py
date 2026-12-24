"""Copies a browser's cookie database including its "-wal" file, where Firefox and
its relatives keep the latest changes, such as a session that has just been opened."""
import os
import shutil


def _state(files):
    result = []
    for file in files:
        try:
            info = os.stat(file)
            result.append((info.st_ino, info.st_size, info.st_mtime_ns))
        except FileNotFoundError:
            result.append(None)
    return result


def copy(database, target):
    database = os.path.realpath(database)  # the -wal is next to the real file
    files = [database, database + "-wal"]
    for _ in range(5):  # again if the browser wrote meanwhile
        before = _state(files)
        shutil.copy(files[0], target)
        try:
            shutil.copy(files[1], target + "-wal")
        except FileNotFoundError:
            if os.path.exists(target + "-wal"):
                os.remove(target + "-wal")
        if _state(files) == before:
            break
