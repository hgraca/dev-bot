---
date: 2026-12-02
keywords: ["kafka", "kafka-streams", "partitions", "msk", "parallelism"]
aliases: ["streams replica ceiling", "how many consumers can a topic support"]
trigger-on: ["kafka-streams-scaling", "msk-topic-partitions"]
---

## A Kafka Streams consumer's ceiling is the source topic's partition count

Scaling an enricher/consumer Deployment adds StreamThreads, but Kafka Streams assigns **at most one active thread per partition**. Going past the partition count buys idle pods, not throughput — so size the replica count against the topic first.

Get the number from the MSK control plane without a Kafka client:

```
kafka DescribeTopic ClusterArn=<arn> TopicName=estimates
→ PartitionCount: 10, ReplicationFactor: 3
```

In one real case the service ran 3 replicas against a 10-partition topic: 30% of the parallelism it already had, while lag climbed from ~10 to ~9,700 over five hours with zero pod restarts. Raising to 10 drained ~27,000 messages in about an hour.

Two follow-ons worth remembering: a rebalance on scale-up pauses consumption briefly, so the first 5-minute Bucket after scaling understates the new rate; and if each message costs external HTTP calls (geocoding, lookups), the *pods* stop being the ceiling and the upstream service does — watch its error rate before sizing off partitions alone.
