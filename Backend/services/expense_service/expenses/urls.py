from rest_framework.routers import DefaultRouter

from expenses.views import CategoryViewSet, ExpenseViewSet

router = DefaultRouter()
router.register('expenses', ExpenseViewSet, basename='expense')
router.register('categories', CategoryViewSet, basename='category')

urlpatterns = router.urls
