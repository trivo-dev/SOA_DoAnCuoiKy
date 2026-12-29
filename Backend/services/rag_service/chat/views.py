import logging

from drf_spectacular.utils import extend_schema
from rest_framework import status
from rest_framework.response import Response
from rest_framework.throttling import UserRateThrottle
from rest_framework.views import APIView

from chat.gemini import GeminiBusy, GeminiError
from chat.rag import answer_question
from chat.serializers import ChatRequestSerializer, ChatResponseSerializer

logger = logging.getLogger(__name__)


class ChatThrottle(UserRateThrottle):
    scope = 'chat'


class ChatView(APIView):
    """Hỏi trợ lý. Câu trả lời chỉ dựa trên tài liệu trong knowledge/, kèm danh sách nguồn."""

    throttle_classes = [ChatThrottle]

    @extend_schema(request=ChatRequestSerializer, responses=ChatResponseSerializer)
    def post(self, request):
        serializer = ChatRequestSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        try:
            result = answer_question(serializer.validated_data['question'])
        except GeminiBusy as error:
            logger.warning('Gemini tạm thời không trả lời: %s', error)
            detail = 'Trợ lý đang bận. Vui lòng thử lại sau ít phút.'
            return Response({'detail': detail}, status=status.HTTP_503_SERVICE_UNAVAILABLE)
        except GeminiError as error:
            logger.error('Gemini báo lỗi: %s', error)
            detail = 'Trợ lý gặp lỗi khi trả lời. Vui lòng thử câu hỏi khác.'
            return Response({'detail': detail}, status=status.HTTP_502_BAD_GATEWAY)
        return Response(ChatResponseSerializer(result).data)
