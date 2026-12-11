output "messages_table_name" {
  value = aws_dynamodb_table.messages.name
}

output "messages_table_arn" {
  value = aws_dynamodb_table.messages.arn
}

output "tickets_table_name" {
  value = aws_dynamodb_table.tickets.name
}

output "tickets_table_arn" {
  value = aws_dynamodb_table.tickets.arn
}

output "faq_bucket_name" {
  value = aws_s3_bucket.faq.bucket
}

output "faq_object_key" {
  value = aws_s3_object.faq.key
}
