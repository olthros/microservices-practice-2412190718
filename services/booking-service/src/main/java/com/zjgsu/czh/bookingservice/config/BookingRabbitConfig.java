package com.zjgsu.czh.bookingservice.config;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.amqp.core.TopicExchange;
import org.springframework.amqp.support.converter.JacksonJsonMessageConverter;
import org.springframework.amqp.support.converter.MessageConverter;
import org.springframework.boot.amqp.autoconfigure.RabbitTemplateCustomizer;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

@Configuration
public class BookingRabbitConfig {

    private static final Logger log = LoggerFactory.getLogger(BookingRabbitConfig.class);

    @Bean
    public MessageConverter jsonMessageConverter() {
        return new JacksonJsonMessageConverter();
    }

    @Bean
    public TopicExchange bookingEventsExchange(
            BookingServiceConfigProperties properties) {
        return new TopicExchange(
                properties.getMessaging().getExchange(), true, false);
    }

    @Bean
    public RabbitTemplateCustomizer rabbitPublisherConfirmCustomizer() {
        return rabbitTemplate -> {
            rabbitTemplate.setConfirmCallback((correlation, ack, cause) -> {
                if (!ack) {
                    log.error("领域事件被 Broker 拒绝（NACK），cause={}", cause);
                } else if (log.isDebugEnabled()) {
                    log.debug("领域事件发布确认 ACK，correlation={}", correlation);
                }
            });
            rabbitTemplate.setReturnsCallback(returned -> log.error(
                    "领域事件不可路由（exchange={} routingKey={} replyText={}）",
                    returned.getExchange(),
                    returned.getRoutingKey(),
                    returned.getReplyText()));
        };
    }
}
