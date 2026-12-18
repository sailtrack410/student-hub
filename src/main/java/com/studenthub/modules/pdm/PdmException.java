package com.studenthub.modules.pdm;

import org.springframework.http.HttpStatus;

/** Messages are fixed: upstream bodies and credential-bearing URLs must not enter errors. */
public class PdmException extends RuntimeException {
    private final String code;
    private final HttpStatus status;
    private PdmException(String code, String message, HttpStatus status) {
        super(message); this.code = code; this.status = status;
    }
    public String code() { return code; }
    public HttpStatus status() { return status; }
    public static PdmException invalid() { return new PdmException("PDM_400_01", "PDM 链接或查询参数不合法", HttpStatus.BAD_REQUEST); }
    public static PdmException disconnected() { return new PdmException("PDM_409_01", "请先导入 PDM 链接", HttpStatus.CONFLICT); }
    public static PdmException expired() { return new PdmException("PDM_401_01", "PDM 授权已失效，请重新导入链接", HttpStatus.UNAUTHORIZED); }
    public static PdmException conflict() { return new PdmException("PDM_409_02", "连接账号已变化，请刷新后确认替换", HttpStatus.CONFLICT); }
    public static PdmException unavailable() { return new PdmException("PDM_502_01", "PDM 服务暂时不可用，请稍后重试", HttpStatus.BAD_GATEWAY); }
    public static PdmException configuration() { return new PdmException("PDM_503_01", "PDM 凭证加密服务尚未配置", HttpStatus.SERVICE_UNAVAILABLE); }
    public static PdmException notFound() { return new PdmException("PDM_404_01", "当前 PDM 账号下没有该记录", HttpStatus.NOT_FOUND); }
}
