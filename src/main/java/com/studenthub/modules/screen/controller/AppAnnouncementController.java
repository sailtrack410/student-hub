package com.studenthub.modules.screen.controller;
import com.studenthub.common.*;
import com.studenthub.modules.screen.service.AppAnnouncementService;
import com.studenthub.modules.identity.security.CurrentUserProvider;
import lombok.RequiredArgsConstructor;
import org.springframework.web.bind.annotation.*;
@RestController @RequestMapping("/api/app/announcements") @RequiredArgsConstructor
public class AppAnnouncementController {
    private final AppAnnouncementService service;
    private final CurrentUserProvider users;
    @GetMapping public Result<PageResult<AppAnnouncementService.Announcement>> list(@RequestParam(defaultValue="1") int pageNum,@RequestParam(defaultValue="10") int pageSize){return Result.success(service.page(users.requireCurrentUser().userId(),pageNum,pageSize));}
    @GetMapping("/{id}") public Result<AppAnnouncementService.Announcement> detail(@PathVariable Long id){return Result.success(service.detail(users.requireCurrentUser().userId(),id));}
    @PostMapping("/{id}/read") public Result<Void> read(@PathVariable Long id){service.read(users.requireCurrentUser().userId(),id);return Result.success();}
    @PostMapping("/read-all") public Result<Void> readAll(){service.readAll(users.requireCurrentUser().userId());return Result.success();}
}
