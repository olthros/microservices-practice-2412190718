package com.zjgsu.czh.notificationservice.config;

import org.springframework.amqp.core.Binding;
import org.springframework.amqp.core.BindingBuilder;
import org.springframework.amqp.core.Queue;
import org.springframework.amqp.core.QueueBuilder;
import org.springframework.amqp.core.TopicExchange;
import org.springframework.amqp.support.converter.JacksonJsonMessageConverter;
import org.springframework.amqp.support.converter.MessageConverter;
import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

@Configuration
public class RabbitMessagingConfig {

    @Bean
    public MessageConverter jsonMessageConverter() {
        return new JacksonJsonMessageConverter();
    }

    @Bean
    public TopicExchange bookingEventsExchange(
            NotificationServiceConfigProperties properties) {
        return new TopicExchange(
                properties.getMessaging().getExchange(), true, false);
    }

    @Bean
    public Queue bookingNotificationQueue(
            NotificationServiceConfigProperties properties) {
        return QueueBuilder.durable(properties.getMessaging().getQueue())
                .withArgument("x-dead-letter-exchange",
                        properties.getMessaging().getDeadLetterExchange())
                .withArgument("x-dead-letter-routing-key",
                        properties.getMessaging().getDeadLetterRoutingKey())
                .build();
    }

    @Bean
    public TopicExchange bookingEventsDeadLetterExchange(
            NotificationServiceConfigProperties properties) {
        return new TopicExchange(
                properties.getMessaging().getDeadLetterExchange(), true, false);
    }

    @Bean
    public Queue bookingNotificationDeadLetterQueue(
            NotificationServiceConfigProperties properties) {
        return QueueBuilder.durable(
                properties.getMessaging().getDeadLetterQueue()).build();
    }

    @Bean
    public Binding bookingNotificationBinding(
            @Qualifier("bookingNotificationQueue") Queue queue,
            @Qualifier("bookingEventsExchange") TopicExchange exchange,
            NotificationServiceConfigProperties properties) {
        return BindingBuilder.bind(queue)
                .to(exchange)
                .with(properties.getMessaging().getRoutingKey());
    }

    @Bean
    public Binding bookingNotificationDeadLetterBinding(
            @Qualifier("bookingNotificationDeadLetterQueue") Queue queue,
            @Qualifier("bookingEventsDeadLetterExchange") TopicExchange exchange,
            NotificationServiceConfigProperties properties) {
        return BindingBuilder.bind(queue)
                .to(exchange)
                .with(properties.getMessaging().getDeadLetterRoutingKey());
    }
}
