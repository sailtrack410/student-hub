package com.studenthub.modules.aichat.controller;
import com.studenthub.common.Result;
import com.studenthub.modules.aichat.service.AiTodoService;
import com.studenthub.modules.identity.security.CurrentUserProvider;
import jakarta.validation.Valid;
import jakarta.validation.constraints.*;
import lombok.RequiredArgsConstructor;
import org.springframework.web.bind.annotation.*;
import java.util.List;
@RestController @RequestMapping("/api/app/ai/todos") @RequiredArgsConstructor
public class AppAiTodoController {
    private final AiTodoService service;
    private final CurrentUserProvider users;
    public record Add(@NotNull Long messageId,@Min(0) int actionIndex){}
    public record State(@NotBlank @Pattern(regexp="OPEN|DONE") String state){}
    @GetMapping public Result<List<AiTodoService.Todo>> list(@RequestParam(defaultValue="1") int pageNum){return Result.success(service.list(users.requireCurrentUser().userId(),pageNum));}
    @PostMapping public Result<AiTodoService.Todo> add(@RequestBody @Valid Add r){return Result.success(service.add(users.requireCurrentUser().userId(),r.messageId(),r.actionIndex()));}
    @PutMapping("/{id}") public Result<Void> state(@PathVariable Long id,@RequestBody @Valid State r){service.state(users.requireCurrentUser().userId(),id,r.state());return Result.success();}
}
