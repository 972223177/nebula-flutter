/// 统一 UI 状态类型。
/// 5 种状态：idle / loading / success / error / empty
sealed class ViewState<T> {
  const ViewState();
}

class ViewStateIdle<T> extends ViewState<T> {
  const ViewStateIdle();
}

class ViewStateLoading<T> extends ViewState<T> {
  const ViewStateLoading();
}

class ViewStateSuccess<T> extends ViewState<T> {
  final T data;
  const ViewStateSuccess(this.data);
}

class ViewStateError<T> extends ViewState<T> {
  final String message;
  final Object? error;
  final int? code;
  const ViewStateError(this.message, {this.error, this.code});
}

class ViewStateEmpty<T> extends ViewState<T> {
  const ViewStateEmpty();
}
