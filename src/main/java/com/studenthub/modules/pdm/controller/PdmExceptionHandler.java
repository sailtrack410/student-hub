package com.studenthub.modules.pdm.controller;

import com.studenthub.common.Result;
import com.studenthub.modules.pdm.PdmException;
import org.springframework.core.Ordered;
import org.springframework.core.annotation.Order;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.RestControllerAdvice;

@RestControllerAdvice
@Order(Ordered.HIGHEST_PRECEDENCE)
public class PdmExceptionHandler {
    @ExceptionHandler(PdmException.class)
    public ResponseEntity<Result<Void>> handle(PdmException e) {
        return ResponseEntity.status(e.status()).body(Result.failed(e.code(), e.getMessage()));
    }
}
