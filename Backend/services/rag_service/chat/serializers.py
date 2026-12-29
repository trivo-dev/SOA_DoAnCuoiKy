from rest_framework import serializers


class ChatRequestSerializer(serializers.Serializer):
    question = serializers.CharField(max_length=500)


class ChatSourceSerializer(serializers.Serializer):
    title = serializers.CharField()
    source = serializers.CharField()


class ChatResponseSerializer(serializers.Serializer):
    answer = serializers.CharField()
    sources = ChatSourceSerializer(many=True)
