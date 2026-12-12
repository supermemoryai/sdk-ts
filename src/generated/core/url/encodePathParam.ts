import { SupermemoryError } from "../../errors/SupermemoryError.js";

export function encodePathParam(param: unknown): string {
    if (param === null) {
        return "null";
    }
    const typeofParam = typeof param;
    switch (typeofParam) {
        case "undefined":
            return "undefined";
        case "string":
        case "number":
        case "boolean":
            break;
        default:
            param = String(param);
            break;
    }
    const encoded = encodeURIComponent(param as string | number | boolean);
    if (encoded === "" || encoded === "." || encoded === "..") {
        throw new SupermemoryError({
            message: `Invalid path parameter ${JSON.stringify(param)}: it must not be empty, "." or "..".`,
        });
    }
    return encoded;
}
