package com.zjgsu.czh.bookingservice.messaging;

import com.zjgsu.czh.bookingservice.config.BookingServiceConfigProperties;
import com.zjgsu.czh.bookingservice.model.Booking;
import com.zjgsu.czh.messaging.BookingCreatedEvent;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.amqp.rabbit.core.RabbitTemplate;
import org.springframework.stereotype.Component;

import java.time.OffsetDateTime;
import java.util.UUID;

@Component
public class BookingEventPublisher {

    private static final Logger log = LoggerFactory.getLogger(BookingEventPublisher.class);

    private final RabbitTemplate rabbitTemplate;
    private final BookingServiceConfigProperties configProperties;

    public BookingEventPublisher(
            RabbitTemplate rabbitTemplate,
            BookingServiceConfigProperties configProperties) {
        this.rabbitTemplate = rabbitTemplate;
        this.configProperties = configProperties;
    }

    public void publishBookingCreated(Booking booking) {
        BookingCreatedEvent event = new BookingCreatedEvent(
                UUID.randomUUID().toString(),
                "BookingCreated",
                OffsetDateTime.now(),
                booking.getId(),
                booking.getMemberId(),
                booking.getMemberName(),
                booking.getCourseId(),
                booking.getCourseName(),
                booking.getBookedCount());

        String exchange = configProperties.getMessaging().getExchange();
        String routingKey = configProperties.getMessaging().getRoutingKey();

        try {
            rabbitTemplate.convertAndSend(exchange, routingKey, event);
            log.info("已发布领域事件 eventType=BookingCreated exchange={} routingKey={} "
                            + "eventId={} bookingId={} memberId={}",
                    exchange, routingKey, event.eventId(),
                    event.bookingId(), event.memberId());
        } catch (RuntimeException exception) {
            // 通知失败不影响预约结果
            log.error("领域事件发布失败（预约仍成功，通知可能丢失）eventId={} bookingId={}",
                    event.eventId(), event.bookingId(), exception);
        }
    }
}
