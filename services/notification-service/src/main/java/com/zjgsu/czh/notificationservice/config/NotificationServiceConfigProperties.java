package com.zjgsu.czh.notificationservice.config;

import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.stereotype.Component;

@Component
@ConfigurationProperties(prefix = "app")
public class NotificationServiceConfigProperties {

    private String env = "unknown";
    private Config config = new Config();
    private Messaging messaging = new Messaging();

    public String getEnv() {
        return env;
    }

    public void setEnv(String env) {
        this.env = env;
    }

    public Config getConfig() {
        return config;
    }

    public void setConfig(Config config) {
        this.config = config;
    }

    public Messaging getMessaging() {
        return messaging;
    }

    public void setMessaging(Messaging messaging) {
        this.messaging = messaging;
    }

    public static class Config {
        private String marker = "not-from-nacos";

        public String getMarker() {
            return marker;
        }

        public void setMarker(String marker) {
            this.marker = marker;
        }
    }

    public static class Messaging {
        private String exchange = "gym.booking.events";
        private String queue = "gym.booking.notification.queue";
        private String routingKey = "gym.booking.created";
        private String deadLetterExchange = "gym.booking.events.dlx";
        private String deadLetterQueue = "gym.booking.notification.dlq";
        private String deadLetterRoutingKey = "gym.booking.notification.dlq";
        private String failOnCoursePrefix = "FAIL-";

        public String getExchange() {
            return exchange;
        }

        public void setExchange(String exchange) {
            this.exchange = exchange;
        }

        public String getQueue() {
            return queue;
        }

        public void setQueue(String queue) {
            this.queue = queue;
        }

        public String getRoutingKey() {
            return routingKey;
        }

        public void setRoutingKey(String routingKey) {
            this.routingKey = routingKey;
        }

        public String getDeadLetterExchange() {
            return deadLetterExchange;
        }

        public void setDeadLetterExchange(String deadLetterExchange) {
            this.deadLetterExchange = deadLetterExchange;
        }

        public String getDeadLetterQueue() {
            return deadLetterQueue;
        }

        public void setDeadLetterQueue(String deadLetterQueue) {
            this.deadLetterQueue = deadLetterQueue;
        }

        public String getDeadLetterRoutingKey() {
            return deadLetterRoutingKey;
        }

        public void setDeadLetterRoutingKey(String deadLetterRoutingKey) {
            this.deadLetterRoutingKey = deadLetterRoutingKey;
        }

        public String getFailOnCoursePrefix() {
            return failOnCoursePrefix;
        }

        public void setFailOnCoursePrefix(String failOnCoursePrefix) {
            this.failOnCoursePrefix = failOnCoursePrefix;
        }
    }
}
