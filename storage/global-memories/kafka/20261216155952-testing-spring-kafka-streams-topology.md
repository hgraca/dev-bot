---
date: 2026-12-16
keywords: ["kafka", "topologytestdriver", "spring-kafka", "testing"]
aliases: ["kafka-streams-test-utils", "TestInputTopic", "KafkaStreamsConfiguration asProperties"]
---

## Testing a Spring Kafka Streams topology without a broker

`spring-kafka-test` brings `org.apache.kafka:kafka-streams-test-utils` transitively, so a project that already declares it needs no extra test dependency for `TopologyTestDriver`. Build the topology by calling the production `@Bean` factory method against a `MockEnvironment` with the required properties, then drive `TopologyTestDriver` with `TestInputTopic`/`TestOutputTopic`. Keep `processing.guarantee` at `at_least_once` in the test `Properties` and assert the production `exactly_once` setting on the `KafkaStreamsConfiguration` bean separately; note that `KafkaStreamsConfiguration` exposes `asProperties()`, not `Map.get`. For an external HTTP dependency (geocoding, enrichment APIs), start a JDK `com.sun.net.httpserver.HttpServer` on port 0 and point the production base URL property at it: this tests the real client without mocking or refactoring production code, and lets assertions cover query formatting, headers and request count.
