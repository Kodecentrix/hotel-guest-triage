output "queue_arn" {
  value = aws_sqs_queue.main.arn
}

output "queue_url" {
  value = aws_sqs_queue.main.url
}

output "queue_name" {
  value = aws_sqs_queue.main.name
}

output "dlq_name" {
  value = aws_sqs_queue.dlq.name
}

output "staff_topic_arn" {
  value = aws_sns_topic.staff.arn
}

output "alarm_topic_arn" {
  value = aws_sns_topic.alarms.arn
}
