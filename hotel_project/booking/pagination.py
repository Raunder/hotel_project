from rest_framework.pagination import PageNumberPagination


class StandardResultsSetPagination(PageNumberPagination):
    """Пагинация с возможностью запросить размер страницы.

    Клиент передаёт page_size, поэтому интерфейс не дублирует серверную
    константу PAGE_SIZE: число страниц считается из фактического размера
    страницы, который вернул сервер.
    """

    page_size_query_param = 'page_size'
    max_page_size = 100
