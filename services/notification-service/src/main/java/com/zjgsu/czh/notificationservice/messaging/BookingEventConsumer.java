package com.zjgsu.czh.notificationservice.messaging;

import com.zjgsu.czh.messaging.BookingCreatedEvent;
import com.zjgsu.czh.notificationservice.config.NotificationServiceConfigProperties;
import com.zjgsu.czh.notificationservice.service.NotificationService;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.amqp.rabbit.annotation.RabbitListener;
import org.springframework.stereotype.Component;

@Component
public class BookingEventConsumer {

    private static final Logger log = LoggerFactory.getLogger(BookingEventConsumer.class);

    private final NotificationService notificationService;
    private final NotificationServiceConfigProperties configProperties;

    public BookingEventConsumer(
            NotificationService notificationService,
            NotificationServiceConfigProperties configProperties) {
        this.notificationService = notificationService;
        this.configProperties = configProperties;
    }

    @RabbitListener(queues = "${app.messaging.queue:gym.booking.notification.queue}")
    public void onBookingCreated(BookingCreatedEvent event) {
        log.info("收到预约领域事件 eventId={} bookingId={} memberId={} courseName={}",
                event.eventId(),
                event.bookingId(),
                event.memberId(),
                event.courseName());

        String failPrefix = configProperties.getMessaging().getFailOnCoursePrefix();
        if (failPrefix != null
                && !failPrefix.isBlank()
                && event.courseName() != null
                && event.courseName().startsWith(failPrefix)) {
            throw new IllegalStateException(
                    "模拟消费失败：课程名以 " + failPrefix + " 开头"
                            + "（eventId=" + event.eventId() + "）");
        }

        notificationService.handleBookingCreated(event);
    }
}
