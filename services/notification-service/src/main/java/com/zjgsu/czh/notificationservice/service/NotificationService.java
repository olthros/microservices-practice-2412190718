package com.zjgsu.czh.notificationservice.service;

import com.zjgsu.czh.messaging.BookingCreatedEvent;
import com.zjgsu.czh.notificationservice.dto.NotificationResponse;
import com.zjgsu.czh.notificationservice.model.Notification;
import com.zjgsu.czh.notificationservice.repository.NotificationRepository;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

import java.time.OffsetDateTime;
import java.util.List;

@Service
public class NotificationService {

    private static final Logger log = LoggerFactory.getLogger(NotificationService.class);

    private final NotificationRepository notificationRepository;

    public NotificationService(NotificationRepository notificationRepository) {
        this.notificationRepository = notificationRepository;
    }

    @Transactional
    public void handleBookingCreated(BookingCreatedEvent event) {
        if (event == null || event.eventId() == null || event.eventId().isBlank()) {
            throw new IllegalArgumentException("领域事件缺少 eventId，无法处理");
        }

        if (notificationRepository.existsByEventId(event.eventId())) {
            log.info("重复的领域事件已忽略（幂等）eventId={}", event.eventId());
            return;
        }

        String message = String.format(
                "会员 %s 预约课程 %s 成功（预约号 %d，当前已约 %d 人）",
                event.memberName(),
                event.courseName(),
                event.bookingId(),
                event.bookedCount() == null ? 0 : event.bookedCount());

        Notification notification = new Notification(
                event.eventId(),
                event.bookingId(),
                event.memberId(),
                event.memberName(),
                event.courseId(),
                event.courseName(),
                event.bookedCount(),
                "SENT",
                message,
                OffsetDateTime.now());

        Notification saved = notificationRepository.save(notification);

        // 模拟发送通知
        log.info("已生成会员通知 notificationId={} bookingId={} memberId={} message={}",
                saved.getId(), saved.getBookingId(), saved.getMemberId(), saved.getMessage());
    }

    public NotificationResponse findNotification(Long notificationId) {
        return notificationRepository.findById(notificationId)
                .map(NotificationResponse::from)
                .orElseThrow(() -> new ResponseStatusException(
                        HttpStatus.NOT_FOUND,
                        "通知不存在，notificationId=" + notificationId));
    }

    public List<NotificationResponse> listByMember(Long memberId) {
        return notificationRepository
                .findByMemberIdOrderByCreatedAtDesc(memberId)
                .stream()
                .map(NotificationResponse::from)
                .toList();
    }

    public List<NotificationResponse> listRecent() {
        return notificationRepository
                .findTop50ByOrderByCreatedAtDesc()
                .stream()
                .map(NotificationResponse::from)
                .toList();
    }
}
