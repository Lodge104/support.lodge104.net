output "alarm_topic_arn" {
  value = aws_sns_topic.alarms.arn
}

output "rollout_alarm_names" {
  description = "Alarms that gate (and roll back) an ASG instance refresh."
  value = [
    aws_cloudwatch_metric_alarm.target_5xx.alarm_name,
    aws_cloudwatch_metric_alarm.unhealthy_hosts.alarm_name,
  ]
}
