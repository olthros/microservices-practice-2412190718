package com.zjgsu.czh.notificationservice.controller;

import com.zjgsu.czh.notificationservice.dto.NotificationResponse;
import com.zjgsu.czh.notificationservice.service.NotificationService;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import java.util.List;

@RestController
@RequestMapping("/api/notifications")
public class NotificationController {

    private final NotificationService notificationService;

    public NotificationController(NotificationService notificationService) {
        this.notificationService = notificationService;
    }

    @GetMapping("/member/{memberId}")
    public List<NotificationResponse> listByMember(@PathVariable Long memberId) {
        return notificationService.listByMember(memberId);
    }

    @GetMapping
    public List<NotificationResponse> listRecent() {
        return notificationService.listRecent();
    }

    @GetMapping("/{notificationId}")
    public NotificationResponse getNotification(
            @PathVariable Long notificationId) {
        return notificationService.findNotification(notificationId);
    }
}
