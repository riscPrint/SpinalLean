"""Rejections. Each one names a result status from the SpinalLean plan."""


class Reject(Exception):
    """The input has no accepted meaning. `code` is stable; `where` is a source location."""

    def __init__(self, status: str, code: str, message: str, where: str | None = None):
        super().__init__(f"{where}: {message}" if where else message)
        self.status, self.code, self.message, self.where = status, code, message, where

    def as_dict(self) -> dict:
        return {"status": self.status, "code": self.code, "message": self.message, "where": self.where}


def unsupported(code: str, message: str, where: str | None = None) -> Reject:
    return Reject("UNSUPPORTED", code, message, where)


def invalid(code: str, message: str, where: str | None = None) -> Reject:
    return Reject("INVALID_MODEL", code, message, where)
